import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehiclePersistenceFlow` の保存前正規化、途中登録判定、読込・同期・削除フローを検証します。
@MainActor
final class VehiclePersistenceFlowTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case syncFailed
    }

    private final class StubRemoteStore: VehicleRemoteStore {
        var shouldFail = false
        var failureError: (any Error)?
        var snapshot = VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: nil)
        func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot {
            if shouldFail { throw failureError ?? StubError.syncFailed }
            return snapshot
        }
        func saveCatalog(_ vehicles: [VehicleProfile], expectedChangeTag: String?, for accountIdentifier: String) async throws {
            if shouldFail { throw failureError ?? StubError.syncFailed }
        }
        func deleteAllVehicleData(for accountIdentifier: String) async throws {}
    }

    private func makeFlow(
        repository: (any VehicleRepository)? = nil,
        remoteStore: StubRemoteStore? = nil,
        deleteUseCase: DeleteVehicleWithSessionsUseCase? = nil
    ) -> VehiclePersistenceFlow {
        let resolvedRepo = repository ?? AccountScopedVehicleRepositoryFake()
        let syncUseCase = remoteStore.map { SynchronizeVehiclesUseCase(localRepository: resolvedRepo, remoteStore: $0) }
        return VehiclePersistenceFlow(
            repository: resolvedRepo,
            synchronizeVehicles: syncUseCase,
            deleteVehicleWithSessions: deleteUseCase
        )
    }

    /// `prepareVehicleForSave` が VIN トリム・大文字化と非 VIN 未登録接続時の `obdIdentifier` 引継を正しく行うことを検証します。
    ///
    /// 責務: VIN 正規化および非 VIN 途中登録時の `obdIdentifier` 自動引継と、既存値・編集時・VIN あり時の非引継を確認します。
    func testPrepareVehicleForSaveNormalizesVINAndInheritsNonVINOBDIdentifier() {
        let flow = makeFlow()
        let now = Date(timeIntervalSince1970: 500)
        let nonVINActive = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: "OBD-ACTIVE", fields: [], observedAt: now)
        let vinActive = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000001", obdIdentifier: "OBD-ALT", fields: [], observedAt: now)

        // 非 VIN 接続中＋VIN 空登録 → obdIdentifier 引き継ぎ
        let blankManual = VehicleProfile(vin: "  ", obdIdentifier: nil, name: "BRZ")
        let preparedNonVIN = flow.prepareVehicleForSave(blankManual, isRegistration: true, activeUnregistered: nonVINActive, updatedAt: now)
        XCTAssertEqual(preparedNonVIN.vin, "")
        XCTAssertEqual(preparedNonVIN.obdIdentifier, "OBD-ACTIVE")
        XCTAssertEqual(preparedNonVIN.updatedAt, now)

        // VIN 入力あり → 大文字・トリム正規化され、obdIdentifier は引き継がない
        let manualWithVIN = VehicleProfile(vin: " jf1zd8a11p9000002 ", obdIdentifier: nil, name: "GR86")
        let preparedWithVIN = flow.prepareVehicleForSave(manualWithVIN, isRegistration: true, activeUnregistered: nonVINActive, updatedAt: now)
        XCTAssertEqual(preparedWithVIN.vin, "JF1ZD8A11P9000002")
        XCTAssertNil(preparedWithVIN.obdIdentifier)

        // 編集時は引き継がない
        let edited = flow.prepareVehicleForSave(blankManual, isRegistration: false, activeUnregistered: nonVINActive, updatedAt: now)
        XCTAssertNil(edited.obdIdentifier)

        // 進行中未登録接続が VIN 持ちなら obdIdentifier は引き継がない
        let preparedWithVINActive = flow.prepareVehicleForSave(blankManual, isRegistration: true, activeUnregistered: vinActive, updatedAt: now)
        XCTAssertNil(preparedWithVINActive.obdIdentifier)
    }

    /// `unregisteredRegistrationDisposition` が観測 VIN あり・なし時の途中登録を正確に判別することを検証します。
    ///
    /// 責務: 観測 VIN 一致での重複防止と別 VIN 手動追加での誤紐付け防止を確認します。
    func testUnregisteredRegistrationDispositionWithActiveAndObservedVIN() {
        let flow = makeFlow()
        let now = Date(timeIntervalSince1970: 100)
        let vinActive = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000001", obdIdentifier: "OBD-1", fields: [], observedAt: now)

        // active == nil → none
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(saved: VehicleProfile(vin: "VIN", name: "A"), active: nil, origin: .garageManual),
            .none
        )
        // 観測 VIN 一致 → observedVINMatched
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "jf1zd8a11p9000001", name: "A"),
                active: vinActive,
                origin: .garageManual
            ),
            .observedVINMatched
        )
        // 観測 VIN あり中に別 VIN 手動追加 → none（誤紐付け防止）
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "OTHERVIN123456789", name: "Other"),
                active: vinActive,
                origin: .garageManual
            ),
            .none
        )
        // 観測 VIN あり中に明示的途中登録導線＋OBD 識別子一致＋VIN 空 → notifyUnregisteredConnection
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "", obdIdentifier: "obd-1", name: "A"),
                active: vinActive,
                origin: .unregisteredConnection
            ),
            .notifyUnregisteredConnection
        )
    }

    /// `unregisteredRegistrationDisposition` が非 VIN・識別不能接続中の途中登録を正確に判別することを検証します。
    ///
    /// 責務: 非 VIN／識別不能接続中の途中登録導線と OBD 識別子一致判定を確認します。
    func testUnregisteredRegistrationDispositionWithNonVINOrUnknownConnection() {
        let flow = makeFlow()
        let now = Date(timeIntervalSince1970: 100)
        let obdActive = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: "OBD-2", fields: [], observedAt: now)
        let unknownActive = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: nil, fields: [], observedAt: now)

        // 非 VIN 接続中に明示的途中登録導線 → notifyUnregisteredConnection
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "NEWVIN", name: "A"),
                active: obdActive,
                origin: .unregisteredConnection
            ),
            .notifyUnregisteredConnection
        )
        // 非 VIN 接続中に手動追加で OBD 識別子一致＋VIN 空 → notifyUnregisteredConnection
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "", obdIdentifier: " obd-2 ", name: "A"),
                active: obdActive,
                origin: .garageManual
            ),
            .notifyUnregisteredConnection
        )
        // 非 VIN 接続中に別 VIN 手動追加 → none
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "OTHER", name: "A"),
                active: obdActive,
                origin: .garageManual
            ),
            .none
        )
        // 識別不能接続中の VIN 空登録 → notifyUnregisteredConnection
        XCTAssertEqual(
            flow.unregisteredRegistrationDisposition(
                saved: VehicleProfile(vin: "", name: "A"),
                active: unknownActive,
                origin: .garageManual
            ),
            .notifyUnregisteredConnection
        )
    }

    /// `executeLoad` と `applyLoadedOutcome` が同期成功・同期失敗ローカルフォールバック・全失敗・編集中ガードを扱うことを検証します。
    ///
    /// 責務: 同期失敗時 `.idle`＋`garage.error.sync` で Home 乗っ取りを防ぎ、編集中状態の上書きを防ぐことを確認します。
    func testExecuteLoadAndApplyLoadedOutcome() async {
        let repo = AccountScopedVehicleRepositoryFake()
        let vehicle = VehicleProfile(vin: "VIN-1", name: "BRZ")
        repo.vehiclesByAccount["acc"] = [vehicle]
        let remote = StubRemoteStore()
        let flow = makeFlow(repository: repo, remoteStore: remote)

        // 同期成功
        let success = await flow.executeLoad(for: "acc", currentVehicles: [])
        var state = VehicleManagementState()
        state.phase = .loading
        _ = flow.applyLoadedOutcome(success, to: &state, specialModelCodes: { _ in [vehicle.id: "ZD8"] })
        XCTAssertEqual(state.vehicles, [vehicle])
        XCTAssertEqual(state.phase, .idle)
        XCTAssertNil(state.failureKey)
        XCTAssertTrue(state.hasLoadedVehicles)
        XCTAssertEqual(state.specialPIDModelCodeByVehicleID, [vehicle.id: "ZD8"])

        // 同期失敗＋ローカル成功 → ローカル表示＋sync エラー、phase は .idle
        remote.shouldFail = true
        let fallback = await flow.executeLoad(for: "acc", currentVehicles: [])
        state.phase = .loading
        _ = flow.applyLoadedOutcome(fallback, to: &state, specialModelCodes: { _ in nil })
        XCTAssertEqual(state.vehicles, [vehicle])
        XCTAssertEqual(state.phase, .idle)
        XCTAssertEqual(state.failureKey, "garage.error.sync")

        // 同期・ローカルとも失敗 → .failed outcome で .idle＋error
        repo.loadFailure = StubError.syncFailed
        let bothFailed = await flow.executeLoad(for: "acc", currentVehicles: [])
        state.phase = .loading
        _ = flow.applyLoadedOutcome(bothFailed, to: &state, specialModelCodes: { _ in nil })
        XCTAssertEqual(state.phase, .idle)
        XCTAssertEqual(state.failureKey, "garage.error.sync")

        // 編集中（canApplyLoadedOutcome == false）は上書きされない
        state.phase = .editing
        state.editingVehicle = vehicle
        state.vehicles = []
        _ = flow.applyLoadedOutcome(success, to: &state, specialModelCodes: { _ in nil })
        XCTAssertTrue(state.vehicles.isEmpty)
        XCTAssertEqual(state.phase, .editing)

        // synchronizeVehicles == nil 経路のマージとアップロード対象返却
        repo.loadFailure = nil
        let localOnly = VehicleProfile(vin: "LOCAL", name: "Local", updatedAt: Date(timeIntervalSince1970: 999))
        let legacyFlow = makeFlow(repository: repo, remoteStore: nil)
        let legacyOutcome = await legacyFlow.executeLoad(for: "acc", currentVehicles: [localOnly])
        state = VehicleManagementState()
        let uploadTargets = legacyFlow.applyLoadedOutcome(legacyOutcome, to: &state, specialModelCodes: { _ in nil })
        XCTAssertEqual(uploadTargets, [localOnly])
    }

    /// `executeSynchronizeAfterSave`, `applyPostSaveSyncOutcome`, `executeDelete`, `applyDeletedCleanup`, `applySessionActivityChanged` を検証します。
    ///
    /// 責務: 保存後同期、削除の各種終了結果とクリーンアップ、セッション終了時の `.readyToConnect` 解除を確認します。
    func testPostSaveSyncDeleteOutcomesAndCleanup() async {
        let repo = AccountScopedVehicleRepositoryFake()
        let v1 = VehicleProfile(vin: "VIN-1", name: "BRZ")
        repo.vehiclesByAccount["acc"] = [v1]
        let remote = StubRemoteStore()
        let flow = makeFlow(repository: repo, remoteStore: remote)

        // 保存後同期成功・失敗
        let syncOK = await flow.executeSynchronizeAfterSave(accountIdentifier: "acc")
        var state = VehicleManagementState()
        flow.applyPostSaveSyncOutcome(syncOK, to: &state, specialModelCodes: { _ in [v1.id: "ZD8"] })
        XCTAssertEqual(state.vehicles, [v1])

        // 編集中なら vehicles は上書きしない
        state.editingVehicle = v1
        state.vehicles = []
        flow.applyPostSaveSyncOutcome(.synchronized([v1]), to: &state, specialModelCodes: { _ in nil })
        XCTAssertTrue(state.vehicles.isEmpty)

        remote.shouldFail = true
        let syncFail = await flow.executeSynchronizeAfterSave(accountIdentifier: "acc")
        flow.applyPostSaveSyncOutcome(syncFail, to: &state, specialModelCodes: { _ in nil })
        XCTAssertEqual(state.failureKey, "garage.error.sync")

        // 削除ユースケース未設定時は .failed
        let noDeleteResult = await flow.executeDelete(v1.id, accountIdentifier: "acc")
        if case .failed = noDeleteResult {} else { XCTFail("削除ユースケース未注入は .failed のはずです") }

        // 削除後クリーンアップ
        state.vehicles = [v1]
        state.activityByVehicleID[v1.id] = VehicleActivitySummary(sessionCount: 2)
        state.specialPIDModelCodeByVehicleID[v1.id] = "ZD8"
        state.pidSettingsVehicleID = v1.id
        state.pidSelectionItems = [VehiclePIDSelectionItem(id: OBDPIDRequest(service: 1, pid: 0x0C), nameKey: nil, isEnabled: true, vehicleModelCode: nil)]
        state.connectionVehicle = v1
        state.editingVehicle = v1
        state.editingSessionID = UUID()
        flow.applyDeletedCleanup(id: v1.id, reloadedVehicles: nil, to: &state)
        XCTAssertTrue(state.vehicles.isEmpty)
        XCTAssertNil(state.activityByVehicleID[v1.id])
        XCTAssertNil(state.pidSettingsVehicleID)
        XCTAssertTrue(state.pidSelectionItems.isEmpty)
        XCTAssertNil(state.connectionVehicle)
        XCTAssertNil(state.editingVehicle)

        // セッション終了時の状態更新（サインアウト中は変更しない）
        state.phase = .readyToConnect
        state.activeUnregisteredIdentification = VehicleIdentificationSnapshot(vin: "V", fields: [], observedAt: Date())
        flow.applySessionActivityChanged(isSessionActive: false, accountIdentifier: nil, to: &state)
        XCTAssertEqual(state.phase, .readyToConnect)
        flow.applySessionActivityChanged(isSessionActive: true, accountIdentifier: "acc", to: &state)
        XCTAssertEqual(state.phase, .readyToConnect)
        flow.applySessionActivityChanged(isSessionActive: false, accountIdentifier: "acc", to: &state)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertNil(state.activeUnregisteredIdentification)
    }

    /// `executeDelete` が `.activeSession` と `.vehicleSynchronizationFailed` を識別してローカル再読込を返すことを検証します。
    ///
    /// 責務: Step 6 車両同期失敗時にローカル GRDB の実態を再読込して返すことを確認します。
    func testExecuteDeleteMapsActiveSessionAndSyncFailure() async {
        let targetID = VehicleID()
        let activeSession = ConnectionSession(
            accountIdentifier: "acc",
            vehicle: ConnectionSessionVehicle(id: targetID, name: "BRZ", displayIdentifier: "VIN")
        )
        let spyActive = VehicleDeletionDependenciesSpy(sessions: [activeSession])
        let activeUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: spyActive,
            localSessionErasureRepository: spyActive,
            sessionTransferRepository: spyActive,
            vehicleRepository: spyActive
        )
        let activeFlow = makeFlow(deleteUseCase: activeUseCase)
        let activeOutcome = await activeFlow.executeDelete(targetID, accountIdentifier: "acc")
        if case .activeSession = activeOutcome {} else { XCTFail(".activeSession が返る必要があります") }

        let repo = AccountScopedVehicleRepositoryFake()
        let remaining = VehicleProfile(vin: "REMAIN", name: "Remain")
        repo.vehiclesByAccount["acc"] = [remaining]
        let remote = StubRemoteStore()
        remote.shouldFail = true
        let spyEnded = VehicleDeletionDependenciesSpy(sessions: [])
        let syncFailUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: spyEnded,
            localSessionErasureRepository: spyEnded,
            sessionTransferRepository: spyEnded,
            vehicleRepository: spyEnded,
            synchronizeVehicles: SynchronizeVehiclesUseCase(localRepository: repo, remoteStore: remote)
        )
        let failFlow = makeFlow(repository: repo, deleteUseCase: syncFailUseCase)
        let failOutcome = await failFlow.executeDelete(targetID, accountIdentifier: "acc")
        if case let .deletedButSyncFailed(reloaded) = failOutcome {
            XCTAssertEqual(reloaded, [remaining])
        } else {
            XCTFail(".deletedButSyncFailed が返る必要があります")
        }
    }

    /// `prepareVehicleForSave` が車名・メモ・写真等の編集保存および新規途中登録時にも `analysisPreferences` を保持することを検証します。
    ///
    /// 責務: 車両編集保存や `obdIdentifier` 引継ぎに伴う再構築で解析専用設定が欠落しないことを確認します。
    func testPrepareVehicleForSavePreservesAnalysisPreferences() {
        let flow = makeFlow()
        let updatedAt = Date(timeIntervalSince1970: 1_200)
        let preferences = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile(
                warningTemperatureCelsius: 118.0,
                severeTemperatureCelsius: 128.0,
                coldRunThresholdCelsius: 72.0,
                sourcePresetKind: .highViscosity
            ),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .stepped,
                finalDriveRatio: 4.1,
                gearRatios: [3.626, 2.188, 1.541, 1.213, 1.0, 0.767],
                tireCircumferenceMeters: 1.98,
                presetCode: "ZD8-MT"
            )
        )
        let editedVehicle = VehicleProfile(
            id: VehicleID(),
            vin: " jf1zd8a11p9000099 ",
            obdIdentifier: nil,
            name: "BRZ 編集後",
            note: "更新メモ",
            photoData: Data([0xDE, 0xAD, 0xBE, 0xEF]),
            isDefault: true,
            updatedAt: Date(timeIntervalSince1970: 900),
            analysisPreferences: preferences
        )

        let preparedEdit = flow.prepareVehicleForSave(
            editedVehicle,
            isRegistration: false,
            activeUnregistered: nil,
            updatedAt: updatedAt
        )
        XCTAssertEqual(preparedEdit.vin, "JF1ZD8A11P9000099")
        XCTAssertEqual(preparedEdit.name, "BRZ 編集後")
        XCTAssertEqual(preparedEdit.note, "更新メモ")
        XCTAssertEqual(preparedEdit.photoData, Data([0xDE, 0xAD, 0xBE, 0xEF]))
        XCTAssertEqual(preparedEdit.updatedAt, updatedAt)
        XCTAssertEqual(preparedEdit.analysisPreferences, preferences)

        let nonVINActive = VehicleIdentificationSnapshot(
            vin: nil,
            obdIdentifier: "OBD-INHERITED",
            fields: [],
            observedAt: updatedAt
        )
        let registeredVehicle = VehicleProfile(
            vin: " ",
            obdIdentifier: nil,
            name: "GR86",
            analysisPreferences: preferences
        )
        let preparedRegistration = flow.prepareVehicleForSave(
            registeredVehicle,
            isRegistration: true,
            activeUnregistered: nonVINActive,
            updatedAt: updatedAt
        )
        XCTAssertEqual(preparedRegistration.obdIdentifier, "OBD-INHERITED")
        XCTAssertEqual(preparedRegistration.analysisPreferences, preferences)
    }

    /// `applySavedProfile` による `analysisPreferences` 保持、および読込・同期・削除の `CancellationError` 処理を検証します。
    ///
    /// 責務: 保存反映時の解析設定維持と編集一時状態の初期化、ならびに全非同期操作のキャンセル結果返却を確認します。
    func testApplySavedProfilePreservesAnalysisPreferencesAndCancellationOutcomes() async {
        let preferences = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile.preset(for: .heavyDuty),
            transmissionProfile: TransmissionAnalysisProfile(mode: .stepped, finalDriveRatio: 4.1, presetCode: "ZD8-MT")
        )
        let repo = AccountScopedVehicleRepositoryFake()
        let remote = StubRemoteStore()
        let spy = VehicleDeletionDependenciesSpy(sessions: [])
        let cancelledDeleteUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: spy,
            localSessionErasureRepository: spy,
            sessionTransferRepository: spy,
            vehicleRepository: spy,
            performSynchronized: { _ in throw CancellationError() }
        )
        let flow = makeFlow(repository: repo, remoteStore: remote, deleteUseCase: cancelledDeleteUseCase)

        // applySavedProfile: 新規追加および既存更新で analysisPreferences を保持し編集状態を閉じる
        var state = VehicleManagementState()
        let older = VehicleProfile(vin: "VIN-OLD", name: "Old", updatedAt: Date(timeIntervalSince1970: 100))
        state.vehicles = [older]
        state.editingVehicle = older
        state.isSaving = true
        state.phase = .editing

        let inserted = VehicleProfile(
            vin: "VIN-NEW",
            name: "New",
            updatedAt: Date(timeIntervalSince1970: 200),
            analysisPreferences: preferences
        )
        flow.applySavedProfile(inserted, to: &state, specialModelCodes: [inserted.id: "ZD8"])
        XCTAssertEqual(state.vehicles.map(\.id), [inserted.id, older.id])
        XCTAssertEqual(state.vehicles.first?.analysisPreferences, preferences)
        XCTAssertNil(state.editingVehicle)
        XCTAssertFalse(state.isSaving)
        XCTAssertEqual(state.phase, .idle)

        var updated = inserted
        updated.name = "Updated"
        updated.updatedAt = Date(timeIntervalSince1970: 300)
        flow.applySavedProfile(updated, to: &state, specialModelCodes: nil)
        XCTAssertEqual(state.vehicles.first?.name, "Updated")
        XCTAssertEqual(state.vehicles.first?.analysisPreferences, preferences)

        // CancellationError 経路
        remote.shouldFail = true
        remote.failureError = CancellationError()
        let loadCancelled = await flow.executeLoad(for: "acc", currentVehicles: [])
        if case .cancelled = loadCancelled {} else { XCTFail("executeLoad は .cancelled を返すべきです") }

        let postSaveCancelled = await flow.executeSynchronizeAfterSave(accountIdentifier: "acc")
        if case .cancelled = postSaveCancelled {} else { XCTFail("executeSynchronizeAfterSave は .cancelled を返すべきです") }

        repo.loadFailure = CancellationError()
        let legacyFlow = makeFlow(repository: repo, remoteStore: nil)
        let legacyCancelled = await legacyFlow.executeLoad(for: "acc", currentVehicles: [])
        if case .cancelled = legacyCancelled {} else { XCTFail("ローカル読込キャンセルは .cancelled を返すべきです") }

        let deleteCancelled = await flow.executeDelete(inserted.id, accountIdentifier: "acc")
        if case .cancelled = deleteCancelled {} else { XCTFail("executeDelete は .cancelled を返すべきです") }
    }

    /// `prepareVehicleForSave` が `modelCode`（空白トリム・空文字→`nil`）と `inspectionDueDate` を欠落なく引き継ぐことを検証します。
    ///
    /// 責務: 保存準備処理で型式コードと法定検査期限がサイレント消失しないこと、空白のみの型式コードが `nil` になることを確認します。
    func testPrepareVehicleForSavePreservesModelCodeAndInspectionDueDate() {
        let flow = makeFlow()
        let now = Date(timeIntervalSince1970: 1_000)
        let dueDate = Date(timeIntervalSince1970: 1_800_000_000)
        let vehicle = VehicleProfile(
            vin: "JF1ZC6A11G9000001",
            name: "BRZ",
            modelCode: "  ZC6 \n",
            inspectionDueDate: dueDate
        )

        let prepared = flow.prepareVehicleForSave(
            vehicle,
            isRegistration: false,
            activeUnregistered: nil,
            updatedAt: now
        )
        XCTAssertEqual(prepared.modelCode, "ZC6")
        XCTAssertEqual(prepared.inspectionDueDate, dueDate)

        let blankModelCode = VehicleProfile(
            vin: "JF1ZC6A11G9000001",
            name: "BRZ",
            modelCode: "   \t  ",
            inspectionDueDate: nil
        )
        let preparedBlank = flow.prepareVehicleForSave(
            blankModelCode,
            isRegistration: true,
            activeUnregistered: nil,
            updatedAt: now
        )
        XCTAssertNil(preparedBlank.modelCode)
        XCTAssertNil(preparedBlank.inspectionDueDate)
    }
}
