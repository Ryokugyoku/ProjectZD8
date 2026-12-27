import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` の途中登録、写真削除/再選択、保存失敗維持、同期直列化・削除連打ガードを検証します。
@MainActor
final class VehicleManagementModelGarageWorkflowTests: XCTestCase {
    private static let account = "garage-workflow-account"

    /// 非 VIN 手動追加・`unregisteredConnectionRegistrationRequested` による途中登録即時反映と、
    /// 観測 VIN あり時の別 VIN 誤紐付け防止、既存編集更新通知を検証します。
    ///
    /// 責務: `unregisteredConnectionVehicleDidRegister`・`registeredVehicleDidUpdate` の発火条件と識別子引継を確認します。
    func testNonVINUnregisteredRegistrationAndExistingVehicleUpdateNotifications() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        var unregisteredRegistered: [VehicleProfile] = []
        var updatedVehicles: [VehicleProfile] = []
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            unregisteredConnectionVehicleDidRegister: { unregisteredRegistered.append($0) },
            registeredVehicleDidUpdate: { updatedVehicles.append($0) }
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込") { model.state.hasLoadedVehicles }

        // 1. 観測 VIN ありで別 VIN を手動追加しても誤紐付けしない
        let vinSnapshot = VehicleIdentificationSnapshot(vin: "JF1ZD8A11P9000001", obdIdentifier: "OBD-1", fields: [], observedAt: Date())
        model.send(.unregisteredSessionIdentificationChanged(vinSnapshot))
        model.send(.manualRegistrationRequested)
        var separateDraft = try XCTUnwrap(model.state.editingVehicle)
        separateDraft.name = "Other"
        separateDraft = VehicleProfile(id: separateDraft.id, vin: "OTHERVIN123456789", name: "Other")
        model.send(.vehicleSaved(separateDraft))
        try await BLEBoundedWaiter.waitUntil("別 VIN 保存") { model.state.phase == .idle && model.state.vehicles.count == 1 }
        XCTAssertTrue(unregisteredRegistered.isEmpty)

        // 2. 非 VIN 未登録接続中に VIN 空で手動登録 → obdIdentifier 引継＆途中登録発火
        let nonVINSnapshot = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: "OBD-NONVIN", fields: [], observedAt: Date())
        model.send(.unregisteredSessionIdentificationChanged(nonVINSnapshot))
        model.send(.manualRegistrationRequested)
        var manualDraft = try XCTUnwrap(model.state.editingVehicle)
        manualDraft.name = "Track Car"
        model.send(.vehicleSaved(manualDraft))
        try await BLEBoundedWaiter.waitUntil("非 VIN 途中登録") { unregisteredRegistered.count == 1 }
        XCTAssertEqual(unregisteredRegistered.first?.obdIdentifier, "OBD-NONVIN")
        XCTAssertNil(model.state.activeUnregisteredIdentification)

        // 3. 既存編集保存 → registeredVehicleDidUpdate が呼ばれ、connectionVehicle も更新される
        let savedTrack = try XCTUnwrap(unregisteredRegistered.first)
        model.state.connectionVehicle = savedTrack
        model.send(.editRequested(savedTrack.id))
        var edited = try XCTUnwrap(model.state.editingVehicle)
        edited.name = "Track Car v2"
        model.send(.vehicleSaved(edited))
        try await BLEBoundedWaiter.waitUntil("既存編集更新") { updatedVehicles.count == 1 }
        XCTAssertEqual(updatedVehicles.first?.name, "Track Car v2")
        XCTAssertEqual(model.state.connectionVehicle?.name, "Track Car v2")
    }

    /// 写真選択・削除・同一 URL 再選択・取込キャンセル・失敗時の挙動を検証します。
    ///
    /// 責務: `.photoRemoved` で進行中 `photoImportTask` が停止され、`photoRevision` 更新とエラー表示が正しく動くことを確認します。
    func testPhotoSelectionRemovalReselectionCancellationAndFailure() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let photoImporter = GarageWorkflowPhotoImporterFake()
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: photoImporter
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込") { model.state.hasLoadedVehicles }

        model.send(.manualRegistrationRequested)
        let url = URL(fileURLWithPath: "/tmp/sample.jpg")
        let rev0 = model.state.photoRevision

        // 1. 写真取込成功
        model.send(.photoSelected(url))
        try await BLEBoundedWaiter.waitUntil("写真取込完了") { model.state.editingVehicle?.photoData != nil }
        XCTAssertGreaterThan(model.state.photoRevision, rev0)

        // 2. 写真削除 → 同一 URL 再選択でも photoRevision が進んで再反映される
        let revBeforeRemove = model.state.photoRevision
        model.send(.photoRemoved)
        XCTAssertNil(model.state.editingVehicle?.photoData)
        XCTAssertEqual(model.state.photoRevision, revBeforeRemove &+ 1)

        model.send(.photoSelected(url))
        try await BLEBoundedWaiter.waitUntil("同一写真再選択") { model.state.editingVehicle?.photoData != nil }
        XCTAssertEqual(model.state.photoRevision, revBeforeRemove &+ 2)

        // 3. 取込進行中に .photoRemoved を送ると進行中タスクがキャンセルされ古い結果が上書きしない
        var importStarted = false
        photoImporter.onImportStarted = { importStarted = true }
        model.send(.photoSelected(url))
        try await BLEBoundedWaiter.waitUntil("取込待機") { importStarted }
        model.send(.photoRemoved)
        photoImporter.resumeImport()
        try await BLEBoundedWaiter.settle()
        XCTAssertNil(model.state.editingVehicle?.photoData)

        // 4. 取込失敗時は editorFailureKey = "garage.error.photo"
        photoImporter.error = GarageWorkflowPhotoImporterFake.StubError.importFailed
        model.send(.photoSelected(url))
        try await BLEBoundedWaiter.waitUntil("写真失敗") { model.state.editorFailureKey == "garage.error.photo" }
    }

    /// `PhotosPicker` 由来の `.photoDataSelected` 反映と、進行中ファイル取込タスクのキャンセルを検証します。
    ///
    /// 責務: 画像データ直接反映時に `photoRevision` 更新・エラークリア・先行 `photoImportTask` 停止が正しく動くことを確認します。
    func testPhotoDataSelectedUpdatesPhotoAndCancelsPendingFileImport() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let photoImporter = GarageWorkflowPhotoImporterFake()
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: photoImporter
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込") { model.state.hasLoadedVehicles }
        model.send(.manualRegistrationRequested)

        // 先行のファイル取込失敗エラーがあっても .photoDataSelected で即時上書き・クリアされる
        photoImporter.error = GarageWorkflowPhotoImporterFake.StubError.importFailed
        let url = URL(fileURLWithPath: "/tmp/sample.jpg")
        model.send(.photoSelected(url))
        try await BLEBoundedWaiter.waitUntil("写真失敗") { model.state.editorFailureKey == "garage.error.photo" }

        let libraryData = Data([0x89, 0x50, 0x4E, 0x47])
        let revBeforeData = model.state.photoRevision
        model.send(.photoDataSelected(libraryData))
        XCTAssertEqual(model.state.editingVehicle?.photoData, libraryData)
        XCTAssertEqual(model.state.photoRevision, revBeforeData &+ 1)
        XCTAssertNil(model.state.editorFailureKey)

        // 先行の .photoSelected 進行中に .photoDataSelected を送ると古い取込結果が新しい写真を上書きしない
        photoImporter.error = nil
        var importStarted = false
        photoImporter.onImportStarted = { importStarted = true }
        model.send(.photoSelected(url))
        try await BLEBoundedWaiter.waitUntil("取込待機") { importStarted }
        let newerData = Data([0x0A, 0x0B, 0x0C])
        model.send(.photoDataSelected(newerData))
        photoImporter.resumeImport()
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(model.state.editingVehicle?.photoData, newerData)
    }

    /// `photoDataSelected` の異常データ時に既存写真保持・先行ファイル取込停止・再選択復帰および保存中ガードを検証します。
    ///
    /// 責務: 空データ・容量超過時に古い取込結果で上書きされずエラー表示され、再選択で復帰し、保存中は無視されることを確認します。
    func testPhotoDataSelectedFailurePreservesPhotoCancelsImportAndRecovers() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let photoImporter = GarageWorkflowPhotoImporterFake()
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: photoImporter
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("初回読込") { model.state.hasLoadedVehicles }
        model.send(.manualRegistrationRequested)

        let existingData = Data([0x11, 0x22, 0x33])
        model.send(.photoDataSelected(existingData))
        let revWithPhoto = model.state.photoRevision

        // 先行 .photoSelected 進行中に空データ（読込失敗相当）を送ると、古い取込をキャンセルしつつ既存写真を保持する
        var importStarted = false
        photoImporter.onImportStarted = { importStarted = true }
        model.send(.photoSelected(URL(fileURLWithPath: "/tmp/pending.jpg")))
        try await BLEBoundedWaiter.waitUntil("取込待機") { importStarted }

        model.send(.photoDataSelected(Data()))
        XCTAssertEqual(model.state.editorFailureKey, "garage.error.photo")
        XCTAssertEqual(model.state.editingVehicle?.photoData, existingData)
        XCTAssertEqual(model.state.photoRevision, revWithPhoto)

        photoImporter.resumeImport()
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(model.state.editingVehicle?.photoData, existingData)

        // 再選択で有効データを送るとエラーが解消される
        let recoveredData = Data([0x44, 0x55])
        model.send(.photoDataSelected(recoveredData))
        XCTAssertNil(model.state.editorFailureKey)
        XCTAssertEqual(model.state.editingVehicle?.photoData, recoveredData)
        XCTAssertEqual(model.state.photoRevision, revWithPhoto &+ 1)

        // 保存中は .photoDataSelected が無視される
        var draft = try XCTUnwrap(model.state.editingVehicle)
        draft.name = "BRZ"
        var saveStarted = false
        repo.onSaveStarted = { saveStarted = true }
        model.send(.vehicleSaved(draft))
        try await BLEBoundedWaiter.waitUntil("保存開始") { saveStarted }
        model.send(.photoDataSelected(Data([0x99])))
        XCTAssertEqual(model.state.editingVehicle?.photoData, recoveredData)
        repo.resumeSave()
        try await BLEBoundedWaiter.waitUntil("保存完了") { model.state.phase == .idle }
    }

    /// 保存中の二重送信ガード、保存失敗時のエディタ維持、および一覧同期失敗時に Home タブを乗っ取らないことを検証します。
    ///
    /// 責務: `isSaving` 排他、保存失敗時の `.registering`＋`editorFailureKey` 維持、同期失敗時の `.idle` 復帰を確認します。
    func testDoubleSaveGuardSaveFailureRetentionAndSyncFailureDoesNotHijackHome() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let remote = GarageWorkflowRemoteStoreFake()
        remote.error = GarageWorkflowRemoteStoreFake.StubError.syncFailed
        let syncUseCase = SynchronizeVehiclesUseCase(localRepository: repo, remoteStore: remote)
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            synchronizeVehicles: syncUseCase
        )

        // 同期失敗時の読込は .idle + failureKey になり Home タブを乗っ取らない
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("同期失敗フォールバック") {
            model.state.hasLoadedVehicles && model.state.failureKey == "garage.error.sync"
        }
        XCTAssertEqual(model.state.phase, .idle)
        XCTAssertFalse(model.state.shouldPresentRegistrationInHome)

        // 保存二重送信ガードと保存失敗時維持
        model.send(.manualRegistrationRequested)
        var draft = try XCTUnwrap(model.state.editingVehicle)
        draft.name = "My BRZ"
        repo.saveError = GarageWorkflowVehicleRepositoryFake.StubError.saveFailed
        var saveStarted = false
        repo.onSaveStarted = { saveStarted = true }

        model.send(.vehicleSaved(draft))
        XCTAssertTrue(model.state.isSaving)
        try await BLEBoundedWaiter.waitUntil("保存処理中") { saveStarted }

        // 二重送信は無視される
        model.send(.vehicleSaved(draft))
        repo.resumeSave()
        try await BLEBoundedWaiter.waitUntil("保存失敗") { !model.state.isSaving && model.state.editorFailureKey != nil }

        XCTAssertEqual(repo.saveCallCount, 1)
        XCTAssertEqual(model.state.phase, .registering)
        XCTAssertEqual(model.state.editorFailureKey, "garage.error.save")
        XCTAssertEqual(model.state.editingVehicle?.id, draft.id)
        XCTAssertNotNil(model.state.editingSessionID)
        XCTAssertFalse(model.state.shouldPresentRegistrationInHome)

        // エラー解消して再保存すると成功し、保存後同期失敗の failureKey が残る
        repo.saveError = nil
        model.send(.vehicleSaved(draft))
        try await BLEBoundedWaiter.waitUntil("再保存成功") { model.state.phase == .idle && model.state.vehicles.count == 1 }
        try await BLEBoundedWaiter.waitUntil("保存後同期失敗") { model.state.failureKey == "garage.error.sync" }
    }

    /// 読込中の編集開始で古い読込結果が破棄されること、削除連打ガード、および削除後の他 Feature 通知を検証します。
    ///
    /// 責務: `loadTask` 競合防止、`isDeleting` 連打ガード、`.deletedButSyncFailed` 時の再読込と通知を確認します。
    func testLoadTaskCancellationOnEditingDeleteDoubleTapGuardAndSyncFailedDelete() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let v1 = VehicleProfile(vin: "VIN-1", name: "BRZ")
        let v2 = VehicleProfile(vin: "VIN-2", name: "GR86")
        repo.vehiclesByAccount[Self.account] = [v1, v2]
        let remote = GarageWorkflowRemoteStoreFake()
        let deleteSpy = GarageWorkflowDeleteDependenciesSpy()
        deleteSpy.storedSessions = [
            {
                var s = ConnectionSession(
                    accountIdentifier: Self.account,
                    vehicle: ConnectionSessionVehicle(id: v1.id, name: v1.name, displayIdentifier: v1.vin)
                )
                s.endedAt = Date()
                s.endReason = .userDisconnected
                return s
            }()
        ]
        let deleteUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: deleteSpy,
            localSessionErasureRepository: deleteSpy,
            sessionTransferRepository: deleteSpy,
            vehicleRepository: repo,
            synchronizeVehicles: SynchronizeVehiclesUseCase(localRepository: repo, remoteStore: remote)
        )

        var sessionsDeletedCount = 0
        var maintenanceDeletedCount = 0
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            deleteVehicleWithSessions: deleteUseCase,
            vehicleSessionsDidDelete: { sessionsDeletedCount += 1 },
            vehicleMaintenanceDidDelete: { maintenanceDeletedCount += 1 }
        )

        var loadStarted = false
        repo.onLoadStarted = { loadStarted = true }
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("読込開始") { loadStarted }

        // 読込中に編集登録開始すると loadTask がキャンセルされ、解放後も .registering を維持する
        model.send(.manualRegistrationRequested)
        repo.resumeLoad()
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(model.state.phase, .registering)
        XCTAssertNotNil(model.state.editingVehicle)

        // 一旦キャンセルして再読込
        model.send(.registrationCancelled)
        model.send(.refreshRequested)
        try await BLEBoundedWaiter.waitUntil("再読込完了") { model.state.vehicles.count == 2 }

        // 削除連打ガード＋Step 6 同期失敗（ローカル削除は成功済み）
        remote.error = GarageWorkflowRemoteStoreFake.StubError.syncFailed
        var deleteStarted = false
        deleteSpy.onDeleteSessionStarted = { deleteStarted = true }
        model.send(.vehicleDeleted(v1.id))
        XCTAssertTrue(model.state.isDeleting)
        try await BLEBoundedWaiter.waitUntil("削除進行中") { deleteStarted }

        // 連打された 2 回目の削除要求は無視される
        model.send(.vehicleDeleted(v2.id))
        deleteSpy.resumeDelete()
        try await BLEBoundedWaiter.waitUntil("削除完了") { !model.state.isDeleting && model.state.failureKey == "garage.error.sync" }

        XCTAssertEqual(deleteSpy.deleteCallCount, 1)
        XCTAssertEqual(model.state.vehicles.map(\.id), [v2.id])
        XCTAssertEqual(sessionsDeletedCount, 1)
        XCTAssertEqual(maintenanceDeletedCount, 1)
    }

    /// 車両削除の正常完了（`.deleted`）、進行中セッション拒否（`.activeSession`）、失敗（`.failed`）を検証します。
    ///
    /// 責務: `delete` の全結果分岐における状態更新・エラーキー・他 Feature 通知を確認します。
    func testDeleteSuccessActiveSessionAndFailureOutcomes() async throws {
        let repo = GarageWorkflowVehicleRepositoryFake()
        let v1 = VehicleProfile(vin: "VIN-1", name: "BRZ")
        repo.vehiclesByAccount[Self.account] = [v1]
        let deleteSpy = GarageWorkflowDeleteDependenciesSpy()

        // 1. deleteVehicleWithSessions 未設定 → .failed
        let noDeleteModel = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            deleteVehicleWithSessions: nil
        )
        noDeleteModel.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("読込1") { noDeleteModel.state.hasLoadedVehicles }
        noDeleteModel.send(.vehicleDeleted(v1.id))
        try await BLEBoundedWaiter.waitUntil("削除失敗") { !noDeleteModel.state.isDeleting && noDeleteModel.state.failureKey == "garage.error.delete" }

        // 2. 進行中セッションあり → .activeSession
        deleteSpy.storedSessions = [
            ConnectionSession(
                accountIdentifier: Self.account,
                vehicle: ConnectionSessionVehicle(id: v1.id, name: v1.name, displayIdentifier: v1.vin)
            )
        ]
        var sessionDeleteNotified = 0
        var maintenanceDeleteNotified = 0
        let activeUseCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: deleteSpy,
            localSessionErasureRepository: deleteSpy,
            sessionTransferRepository: deleteSpy,
            vehicleRepository: repo
        )
        let model = VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repo,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(
                identification: ScriptedVehicleIdentificationPort(result: .failure(VehicleIdentificationError.connectionFailed))
            ),
            photoImporter: GarageWorkflowPhotoImporterFake(),
            deleteVehicleWithSessions: activeUseCase,
            vehicleSessionsDidDelete: { sessionDeleteNotified += 1 },
            vehicleMaintenanceDidDelete: { maintenanceDeleteNotified += 1 }
        )
        model.send(.accountIdentifierChanged(Self.account))
        try await BLEBoundedWaiter.waitUntil("読込2") { model.state.hasLoadedVehicles }
        model.send(.vehicleDeleted(v1.id))
        try await BLEBoundedWaiter.waitUntil("アクティブセッション拒否") {
            !model.state.isDeleting && model.state.failureKey == "garage.error.delete_active_session"
        }
        XCTAssertEqual(sessionDeleteNotified, 0)

        // 3. セッション終了後に削除 → .deleted
        deleteSpy.storedSessions[0].endedAt = Date()
        deleteSpy.storedSessions[0].endReason = .userDisconnected
        model.send(.vehicleDeleted(v1.id))
        try await BLEBoundedWaiter.waitUntil("正常削除") { !model.state.isDeleting && model.state.vehicles.isEmpty }
        XCTAssertNil(model.state.failureKey)
        XCTAssertEqual(sessionDeleteNotified, 1)
        XCTAssertEqual(maintenanceDeleteNotified, 1)
    }
}
