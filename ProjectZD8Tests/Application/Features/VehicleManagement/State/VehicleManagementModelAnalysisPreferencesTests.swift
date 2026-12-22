import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の `.analysisPreferencesUpdated` 専用パッチ更新（ドラフト非破壊・直列保存・失敗時非先行更新）を検証します。
@MainActor
final class VehicleManagementModelAnalysisPreferencesTests: XCTestCase {
    private static let account = "analysis-pref-account"

    /// 編集中ドラフト（`editingVehicle` / `editingSessionID` / `phase`）を一切破壊せず、
    /// 最新ローカルプロフィールを再読込して `analysisPreferences` と `updatedAt` だけをパッチ保存・同期することを検証します。
    ///
    /// 責務: C1 要件の専用パッチ保存がガレージ編集ドラフトを保ったままローカル・クラウド同期まで完了することを確認します。
    func testAnalysisPreferencesUpdatedPatchesLatestPersistedProfileWithoutDestroyingEditingDraft() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let remote = GarageWorkflowRemoteStoreFake()
        let vehicle = VehicleProfile(
            vin: "JF1ZD8PREF0000001",
            name: "BRZ Original",
            updatedAt: Date(timeIntervalSince1970: 1_000)
        )
        repo.vehiclesByAccount[Self.account] = [vehicle]

        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            synchronizeVehicles: SynchronizeVehiclesUseCase(
                localRepository: repo,
                remoteStore: remote
            )
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込完了") { model.state.hasLoadedVehicles }

        // ガレージで編集ドラフトを開く（editingVehicle / editingSessionID / phase == .editing）
        model.send(.editRequested(vehicle.id))
        var draft = try XCTUnwrap(model.state.editingVehicle)
        draft.name = "Unsaved Garage Draft Name"
        model.state.editingVehicle = draft
        let originalSessionID = try XCTUnwrap(model.state.editingSessionID)

        // 別経路で永続化先がより新しいメモへ更新されていた場合でも最新ローカル再読込からパッチする
        var persistedLatest = vehicle
        persistedLatest.note = "Latest Persisted Note"
        persistedLatest.updatedAt = Date(timeIntervalSince1970: 1_500)
        repo.vehiclesByAccount[Self.account] = [persistedLatest]
        remote.snapshot = VehicleRemoteCatalogSnapshot(vehicles: [persistedLatest], changeTag: "tag-1")

        let newPreferences = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile.preset(for: .highViscosity),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .stepped,
                finalDriveRatio: 4.1,
                gearRatios: [3.626, 2.188, 1.541, 1.213, 1.0, 0.767],
                tireCircumferenceMeters: 1.98,
                presetCode: "ZD8-6MT"
            )
        )

        var completionResult: Result<VehicleProfile, any Error>?
        model.send(
            .analysisPreferencesUpdated(
                vehicleID: vehicle.id,
                preferences: newPreferences,
                completion: { completionResult = $0 }
            )
        )
        try await BLEBoundedWaiter.waitUntil("専用パッチ完了") { completionResult != nil }

        let saved = try XCTUnwrap(completionResult).get()
        XCTAssertEqual(saved.note, "Latest Persisted Note")
        XCTAssertEqual(saved.name, "BRZ Original")
        XCTAssertEqual(saved.analysisPreferences, newPreferences)
        XCTAssertGreaterThan(saved.updatedAt, persistedLatest.updatedAt)

        // 編集中ドラフト・editingSessionID・phase は一切破壊されていない
        XCTAssertEqual(model.state.phase, VehicleManagementState.Phase.editing)
        XCTAssertEqual(model.state.editingSessionID, originalSessionID)
        XCTAssertEqual(model.state.editingVehicle?.name, "Unsaved Garage Draft Name")
        XCTAssertEqual(model.state.vehicles.first(where: { $0.id == vehicle.id })?.analysisPreferences, newPreferences)
        XCTAssertEqual(repo.vehiclesByAccount[Self.account]?.first?.analysisPreferences, newPreferences)
    }

    /// 保存失敗時に `state.vehicles` や編集中ドラフトを先行更新せずエラーを返却することを検証します。
    ///
    /// 責務: ローカル保存エラー時に UI キャッシュと既存設定が汚されないことを確認します。
    func testAnalysisPreferencesUpdateFailureDoesNotPreUpdateStateOrDraft() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let initialPrefs = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile.preset(for: .standard)
        )
        let vehicle = VehicleProfile(
            vin: "JF1ZD8PREF0000002",
            name: "BRZ Safe",
            updatedAt: Date(timeIntervalSince1970: 1_000),
            analysisPreferences: initialPrefs
        )
        repo.vehiclesByAccount[Self.account] = [vehicle]

        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake()
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込完了") { model.state.hasLoadedVehicles }

        model.send(.editRequested(vehicle.id))
        let draftSessionID = model.state.editingSessionID
        repo.saveError = GarageWorkflowVehicleRepositoryFake.StubError.saveFailed

        let updatedPrefs = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile.preset(for: .heavyDuty)
        )
        do {
            _ = try await model.updateAnalysisPreferences(updatedPrefs, for: vehicle.id)
            XCTFail("保存失敗時はエラーを送出すべきです")
        } catch {
            // 期待通りエラー送出
        }

        XCTAssertEqual(model.state.phase, VehicleManagementState.Phase.editing)
        XCTAssertEqual(model.state.editingSessionID, draftSessionID)
        XCTAssertEqual(model.state.vehicles.first?.analysisPreferences, initialPrefs)
        XCTAssertEqual(repo.vehiclesByAccount[Self.account]?.first?.analysisPreferences, initialPrefs)
    }

    /// 未サインインや対象車両不在時に適切な型付きエラーを返すことを検証します。
    ///
    /// 責務: `missingAccount` と `vehicleNotFound` の境界条件を確認します。
    func testAnalysisPreferencesUpdateThrowsMissingAccountAndVehicleNotFound() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake()
        )

        do {
            _ = try await model.updateAnalysisPreferences(VehicleAnalysisPreferences(), for: VehicleID())
            XCTFail("未サインイン時は missingAccount を送出すべきです")
        } catch let error as VehicleAnalysisPreferencesUpdateError {
            XCTAssertEqual(error, .missingAccount)
        }

        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("空一覧読込完了") { model.state.hasLoadedVehicles }

        do {
            _ = try await model.updateAnalysisPreferences(VehicleAnalysisPreferences(), for: VehicleID())
            XCTFail("車両不在時は vehicleNotFound を送出すべきです")
        } catch let error as VehicleAnalysisPreferencesUpdateError {
            XCTAssertEqual(error, .vehicleNotFound)
        }
    }

    /// `loadVehicles` / `saveVehicle` 待機中のアカウント切替・外部キャンセル・キュー置換が
    /// `CancellationError` となり、旧/新アカウント状態を汚染しないことを検証します。
    ///
    /// 責務: `onCancel` ハンドラおよび `isCurrentAccount` 世代ガードの全分岐が実働することを確認します。
    func testAccountSwitchAndTaskCancellationDuringGatedLoadAndSaveIsolateAccounts() async throws {
        let oldVehicle = VehicleProfile(vin: "JF1ZD8PREF0000003", name: "BRZ Old")
        let newVehicle = VehicleProfile(vin: "JF1ZD8PREF0000004", name: "BRZ New")
        let repo = AnalysisPreferencesGatedVehicleRepositoryFake()
        repo.vehiclesByAccount[Self.account] = [oldVehicle]
        repo.vehiclesByAccount["other-account"] = [newVehicle]

        let model = makeModel(repository: repo)
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込完了") { model.state.hasLoadedVehicles }

        // 1. loadVehicles 中にアカウント切替（Task.checkCancellation を踏まずに L156 ガードも通過）
        let loadGate = ConnectionHistoryQueuePauseBox<String, Void>()
        repo.pauseOnLoadKey = "load-hold"
        repo.pauseBox = loadGate
        let targetPrefs = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .highViscosity))
        let loadSwitchTask = Task { try await model.updateAnalysisPreferences(targetPrefs, for: oldVehicle.id) }
        await LocationRecordingBoundedWaiter.waitUntil("loadVehicles 停止待機") { loadGate.isWaiting(for: "load-hold") }
        model.send(.accountIdentifierChanged("other-account"))
        loadGate.resume(for: "load-hold", returning: ())

        do {
            _ = try await loadSwitchTask.value
            XCTFail("アカウント切替時は CancellationError を送出すべきです")
        } catch is CancellationError {}
        try await BLEBoundedWaiter.waitUntil("切替先読込完了") { model.state.hasLoadedVehicles }
        XCTAssertEqual(repo.saveCallCount, 0)
        XCTAssertEqual(model.state.vehicles.map(\.id), [newVehicle.id])
        XCTAssertNil(repo.vehiclesByAccount[Self.account]?.first?.analysisPreferences)

        // 2. saveVehicle 中にアカウント切替（L166 世代ガード通過・新アカウントへ非汚染）
        repo.vehiclesByAccount["other-account"] = [newVehicle]
        let saveGate = ConnectionHistoryQueuePauseBox<String, Void>()
        repo.pauseOnSaveKey = "save-hold"
        repo.pauseBox = saveGate
        let saveSwitchTask = Task { try await model.updateAnalysisPreferences(targetPrefs, for: newVehicle.id) }
        await LocationRecordingBoundedWaiter.waitUntil("saveVehicle 停止待機") { saveGate.isWaiting(for: "save-hold") }
        model.send(.accountIdentifierChanged(Self.account))
        saveGate.resume(for: "save-hold", returning: ())

        do {
            _ = try await saveSwitchTask.value
            XCTFail("保存中のアカウント切替時は CancellationError を送出すべきです")
        } catch is CancellationError {}
        try await BLEBoundedWaiter.waitUntil("再切替先読込完了") { model.state.hasLoadedVehicles }
        XCTAssertEqual(model.state.vehicles.map(\.id), [oldVehicle.id])
    }

    /// 外部 `task.cancel()`・`.analysisPreferencesUpdated` 経由キャンセル・キュー置換時キャンセル、
    /// および `AnalysisVehiclePreferencesAdapter` のモデル解放後 `missingAccount` を検証します。
    func testExternalCancelQueuePreemptionAndDeallocatedAdapter() async throws {
        let vehicle = VehicleProfile(vin: "JF1ZD8PREF0000005", name: "BRZ Cancel")
        let repo = AnalysisPreferencesGatedVehicleRepositoryFake()
        repo.vehiclesByAccount[Self.account] = [vehicle]
        var adapter: AnalysisVehiclePreferencesAdapter?

        do {
            let model = makeModel(repository: repo)
            adapter = AnalysisVehiclePreferencesAdapter(vehicleManagement: { [weak model] in model })
            model.send(.accountIdentifierChanged(Self.account))
            try await BLEBoundedWaiter.waitUntil("初回読込") { model.state.hasLoadedVehicles }

            let box = ConnectionHistoryQueuePauseBox<String, Void>()
            repo.pauseBox = box
            repo.pauseOnLoadKey = "ext-cancel"
            let extTask = Task { try await model.updateAnalysisPreferences(VehicleAnalysisPreferences(), for: vehicle.id) }
            await LocationRecordingBoundedWaiter.waitUntil("ext-cancel 待機") { box.isWaiting(for: "ext-cancel") }
            extTask.cancel()
            box.resume(for: "ext-cancel", returning: ())
            do {
                _ = try await extTask.value
                XCTFail("外部キャンセル時は CancellationError を送出すべきです")
            } catch is CancellationError {}

            var actionOutcome: Result<VehicleProfile, any Error>?
            repo.pauseOnLoadKey = "action-cancel"
            model.send(.analysisPreferencesUpdated(vehicleID: vehicle.id, preferences: VehicleAnalysisPreferences()) {
                actionOutcome = $0
            })
            await LocationRecordingBoundedWaiter.waitUntil("action-cancel 待機") { box.isWaiting(for: "action-cancel") }
            model.send(.refreshRequested)
            box.resume(for: "action-cancel", returning: ())
            try await BLEBoundedWaiter.waitUntil("actionOutcome 受領") { actionOutcome != nil }
            if case .success = actionOutcome {
                XCTFail("後続タスクによるキャンセル時は失敗結果となるべきです")
            }

            var signOutOutcome: Result<VehicleProfile, any Error>?
            repo.pauseOnLoadKey = "signout-cancel"
            model.send(.analysisPreferencesUpdated(vehicleID: vehicle.id, preferences: VehicleAnalysisPreferences()) {
                signOutOutcome = $0
            })
            await LocationRecordingBoundedWaiter.waitUntil("signout-cancel 待機") { box.isWaiting(for: "signout-cancel") }
            model.send(.accountIdentifierChanged(nil))
            box.resume(for: "signout-cancel", returning: ())
            try await BLEBoundedWaiter.waitUntil("signOutOutcome 受領") { signOutOutcome != nil }
            if case .success = signOutOutcome {
                XCTFail("サインアウトキャンセル時は失敗結果となるべきです")
            }
        }

        do {
            _ = try await adapter?.updatePreferences(VehicleAnalysisPreferences(), for: vehicle.id)
            XCTFail("モデル解放後は missingAccount を送出すべきです")
        } catch let error as VehicleAnalysisPreferencesUpdateError {
            XCTAssertEqual(error, .missingAccount)
        }
    }

    /// `connectionVehicle` 同期更新、未載車両の追加反映、CloudKit 同期失敗時の状態反映、
    /// および `.connectionSessionActivityChanged` 委譲を検証します。
    func testConnectionVehicleSyncAppendNewVehicleAndCloudSyncFailure() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let remote = GarageWorkflowRemoteStoreFake()
        let vehicleA = VehicleProfile(vin: "JF1ZD8PREF0000006", name: "BRZ Connected")
        let vehicleB = VehicleProfile(vin: "JF1ZD8PREF0000007", name: "BRZ AddedLater")
        repo.vehiclesByAccount[Self.account] = [vehicleA]

        let model = makeModel(repository: repo, remote: remote)
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込完了") { model.state.hasLoadedVehicles }
        model.state.connectionVehicle = vehicleA
        model.send(.connectionSessionActivityChanged(isSessionActive: true))

        remote.error = GarageWorkflowRemoteStoreFake.StubError.syncFailed
        let prefsA = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .lowViscosity))
        let savedA = try await model.updateAnalysisPreferences(prefsA, for: vehicleA.id)

        XCTAssertEqual(savedA.analysisPreferences, prefsA)
        XCTAssertEqual(model.state.connectionVehicle?.analysisPreferences, prefsA)
        XCTAssertEqual(model.state.failureKey, "garage.error.sync")

        repo.vehiclesByAccount[Self.account] = [savedA, vehicleB]
        let prefsB = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .heavyDuty))
        let savedB = try await model.updateAnalysisPreferences(prefsB, for: vehicleB.id)
        XCTAssertEqual(savedB.analysisPreferences, prefsB)
        XCTAssertEqual(model.state.vehicles.first(where: { $0.id == vehicleB.id })?.analysisPreferences, prefsB)
    }

    private func makeModel(
        repository: any VehicleRepository,
        remote: GarageWorkflowRemoteStoreFake? = nil
    ) -> VehicleManagementModel {
        let syncUseCase = remote.map {
            SynchronizeVehiclesUseCase(localRepository: repository, remoteStore: $0)
        }
        return VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            synchronizeVehicles: syncUseCase
        )
    }
}

/// キャンセル時も直ちに例外を投げずに待機・復帰して世代ガードを通過させられるテスト用リポジトリです。
@MainActor
private final class AnalysisPreferencesGatedVehicleRepositoryFake: VehicleRepository {
    var vehiclesByAccount: [String: [VehicleProfile]] = [:]
    var pauseBox: ConnectionHistoryQueuePauseBox<String, Void>?
    var pauseOnLoadKey: String?
    var pauseOnSaveKey: String?
    private(set) var saveCallCount = 0

    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let key = pauseOnLoadKey, let pauseBox {
            pauseOnLoadKey = nil
            try? await pauseBox.pause(for: key)
        }
        return (vehiclesByAccount[accountIdentifier] ?? []).filter { $0.deletedAt == nil }
    }

    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        vehiclesByAccount[accountIdentifier] ?? []
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
        saveCallCount += 1
        if let key = pauseOnSaveKey, let pauseBox {
            pauseOnSaveKey = nil
            try? await pauseBox.pause(for: key)
        }
        var list = vehiclesByAccount[accountIdentifier] ?? []
        list.removeAll { $0.id == vehicle.id }
        list.append(vehicle)
        vehiclesByAccount[accountIdentifier] = list
    }

    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier] = vehicles
    }

    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier]?.removeAll { $0.id == id }
    }

    func deleteAllVehicles(for accountIdentifier: String) async throws {
        vehiclesByAccount[accountIdentifier] = nil
    }
}
