import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` / `MaintenanceSyncCoordinator` / `MaintenancePersistenceFlow` の編集中同期保護・エラー分離・即時反映を検証します。
@MainActor
final class MaintenanceModelSyncGuardTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private static let maximumYields = 2_000

    private enum StubError: Error, Equatable {
        case syncFailed
    }

    /// 編集中（通常編集・写真エラー保持中・保存失敗後）に `refreshRequested` が来ても同期が走らずドラフトと `editorFailureKey` が保持され、
    /// 編集終了後に保留同期が自動実行されることを検証します。
    ///
    /// 責務: カメラ / `PhotosPicker` 戻り等による `scenePhase == .active` 自動同期から編集状態・エラー表示を守る動作を確認します。
    func testRefreshDuringEditingIsDeferredPreservesDraftAndEditorFailureAndRunsAfterClose() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let importer = ControllableMaintenancePhotoImporter()
        let model = makeModel(repository: repo, remote: remote, photoImporter: importer)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "BRZ")]))

        model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        let initialSessionID = model.state.editingSessionID
        XCTAssertNotNil(initialSessionID)
        var draft = try XCTUnwrap(model.state.draft)
        draft.notes = "カメラ戻り前メモ"
        model.send(.draftChanged(draft))

        // 写真空エラー → editorFailureKey が立ち、failureKey には波及しない
        model.send(.photoDataAdded(Data()))
        XCTAssertEqual(model.state.editorFailureKey, "maintenance.error.photo")
        XCTAssertNil(model.state.failureKey)

        let fetchesBeforeRefresh = remote.fetchCount(for: "account-a")
        // 編集中に refreshRequested（カメラ / PhotosPicker 復帰相当）
        model.send(.refreshRequested)
        await settle()

        XCTAssertEqual(remote.fetchCount(for: "account-a"), fetchesBeforeRefresh)
        XCTAssertEqual(model.state.phase, .editing)
        XCTAssertEqual(model.state.editingSessionID, initialSessionID)
        XCTAssertEqual(model.state.draft?.notes, "カメラ戻り前メモ")
        XCTAssertEqual(model.state.editorFailureKey, "maintenance.error.photo")
        XCTAssertFalse(model.state.isSyncing)

        // editorFailureDismissed でエディタエラーのみ解除
        model.send(.editorFailureDismissed)
        XCTAssertNil(model.state.editorFailureKey)

        // 破棄確認経由で編集を閉じると保留同期が自動実行される
        let remoteAdded = makeRecord(vehicleID: F.vehicleA, title: "From Cloud")
        remote.recordsByAccount["account-a"] = [remoteAdded]
        model.send(.editingCancelled)
        XCTAssertEqual(model.state.pendingConfirmation, .discardChanges(next: .close))
        model.send(.confirmationAccepted)

        await assertWaitUntil {
            remote.fetchCount(for: "account-a") == fetchesBeforeRefresh + 1
                && model.state.phase == .idle
        }
        XCTAssertEqual(model.state.records.map(\.id), [remoteAdded.id])
    }

    /// 編集中に `refreshRequested` 保留がある場合、`.edit` / `.create` への切替では即時再開せず、
    /// `.selectVehicle` または未変更終了・一覧確認取り下げ後に保留同期が実行されることを検証します。
    ///
    /// 責務: `pendingRefreshAfterEditing` の消化条件（編集終了／一覧確認取り下げ）とアカウント切替リセットを確認します。
    func testDeferredRefreshResumesAcrossTransitionsAndResetsOnAccountSwitch() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let r1 = makeRecord(vehicleID: F.vehicleA, title: "R1", performedAt: F.date(2025, 5, 1))
        let r2 = makeRecord(vehicleID: F.vehicleA, title: "R2", performedAt: F.date(2025, 5, 2))
        repo.recordsByAccount["account-a"] = [r1, r2]
        remote.recordsByAccount["account-a"] = [r1, r2]
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([
            VehicleProfile(id: F.vehicleA, vin: "V1", name: "A"),
            VehicleProfile(id: F.vehicleB, vin: "V2", name: "B")
        ]))

        // 編集中に refreshRequested → 別記録への破棄切替 (.edit) ではまだ編集継続中のため同期は発火しない
        model.send(.editRequested(r1.id))
        var draft = try XCTUnwrap(model.state.draft)
        draft.notes = "変更"
        model.send(.draftChanged(draft))
        let fetchesDuringEdit = remote.fetchCount(for: "account-a")
        model.send(.refreshRequested)
        model.send(.editRequested(r2.id))
        model.send(.confirmationAccepted)
        await settle()
        XCTAssertNotNil(model.state.draft)
        XCTAssertEqual(remote.fetchCount(for: "account-a"), fetchesDuringEdit)

        // さらに車両切替（未変更なら即時切替）で編集を離脱すると保留同期が実行される
        model.send(.vehicleSelected(F.vehicleB))
        await assertWaitUntil {
            remote.fetchCount(for: "account-a") == fetchesDuringEdit + 1 && model.state.phase == .idle
        }
        XCTAssertEqual(model.state.selectedVehicleID, F.vehicleB)

        // 一覧の削除確認中に refreshRequested → confirmationDismissed で保留同期が実行される
        let fetchesBeforeConfirm = remote.fetchCount(for: "account-a")
        model.send(.deleteRequested(r1.id))
        model.send(.refreshRequested)
        await settle()
        XCTAssertEqual(remote.fetchCount(for: "account-a"), fetchesBeforeConfirm)
        model.send(.confirmationDismissed)
        await assertWaitUntil {
            remote.fetchCount(for: "account-a") == fetchesBeforeConfirm + 1 && model.state.phase == .idle
        }

        // アカウント切替時に pendingRefreshAfterEditing がリセットされ新アカウントへ持ち越されない
        model.send(.editRequested(r1.id))
        model.send(.refreshRequested)
        model.send(.accountIdentifierChanged("account-b"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleB, vin: "V2", name: "B")]))
        let fetchesInB = remote.fetchCount(for: "account-b")
        model.send(.createRequested(.freeform))
        model.send(.editingCancelled)
        await settle()
        XCTAssertEqual(remote.fetchCount(for: "account-b"), fetchesInB)
    }

    /// 同期実行中に編集を開始すると進行中 `syncTask` がキャンセルされて遅延応答を無視し、編集終了後に再同期が走ることを検証します。
    ///
    /// 責務: `cancelForEditing` の世代管理・遅延応答防御・中断同期の自動再開を確認します。
    func testEditingCancelsInFlightSyncIgnoresStaleFailureAndResumesAfterEditing() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "V1", name: "A")]))

        remote.heldFetchAccounts.insert("account-a")
        model.send(.refreshRequested)
        await assertWaitUntil { remote.isWaitingFetch(for: "account-a") && model.state.isSyncing }

        model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        XCTAssertFalse(model.state.isSyncing)
        XCTAssertEqual(model.state.phase, .editing)

        // 中断された旧 syncTask へエラーを返しても編集中状態を壊さない
        remote.heldFetchAccounts.remove("account-a")
        remote.resumeFetch(for: "account-a", with: .failure(StubError.syncFailed))
        await settle()
        XCTAssertEqual(model.state.phase, .editing)
        XCTAssertNil(model.state.failureKey)
        XCTAssertNil(model.state.editorFailureKey)
        XCTAssertNotNil(model.state.draft)

        // 編集終了後に中断分の再同期が自動再開する
        let fetchesBeforeCancel = remote.fetchCount(for: "account-a")
        model.send(.editingCancelled)
        await assertWaitUntil {
            remote.fetchCount(for: "account-a") == fetchesBeforeCancel + 1 && model.state.phase == .idle
        }
    }

    /// `saveRequested` の二重送信防止、保存中の写真取込キャンセル・追加抑止、失敗時 `.editing` 復帰を検証します。
    ///
    /// 責務: 保存と写真取込タスクの競合・エラー回復パスを確認します。
    func testSaveDoubleTapGuardCancelsPhotoImportAndRecoversToEditingOnFailure() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let importer = ControllableMaintenancePhotoImporter()
        importer.holds = true
        let model = makeModel(repository: repo, remote: remote, photoImporter: importer)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "V1", name: "A")]))
        model.send(.createRequested(.part(F.oil, .periodicReplacement)))

        // 写真取込中に saveRequested → 取込キャンセル & 二重保存ガード
        model.send(.photoSelected(URL(fileURLWithPath: "/tmp/p1.jpg")))
        await assertWaitUntil { importer.pendingCount == 1 }

        repo.holdsSave = true
        model.send(.saveRequested)
        XCTAssertEqual(model.state.phase, .saving)
        await assertWaitUntil { repo.isWaitingSave }

        // 保存中は再度の saveRequested / photoSelected / photoDataAdded をすべて無視
        model.send(.saveRequested)
        model.send(.photoSelected(URL(fileURLWithPath: "/tmp/p2.jpg")))
        model.send(.photoDataAdded(Data([0x99])))
        XCTAssertEqual(importer.pendingCount, 1)
        XCTAssertEqual(model.state.draft?.photos.count, 0)

        // 先行取込の遅延失敗が届いても saving 中のエラーにならない
        importer.resumeOldest(with: .failure(CocoaError(.fileReadUnknown)))
        await settle()
        XCTAssertNil(model.state.editorFailureKey)

        // 保存失敗時は .editing に復帰し editorFailureKey が設定される
        repo.resumeSave(with: .failure(CocoaError(.fileWriteUnknown)))
        await assertWaitUntil { model.state.phase == .editing && model.state.editorFailureKey == "maintenance.error.save" }
        XCTAssertNil(model.state.failureKey)
        XCTAssertNotNil(model.state.draft)
    }

    /// 保存・削除完了直後に同期完了を待たず `state.records` と `selectedRecordID` が更新され、
    /// エディタ内削除失敗時は `editorFailureKey` へ入ることを検証します。
    ///
    /// 責務: 即時反映と削除失敗の呼び出し元別エラー振り分けを確認します。
    func testSaveAndDeleteUpdateRecordsImmediatelyAndEditorDeleteFailureSetsEditorFailureKey() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "V1", name: "A")]))

        // 保存後同期が保留された状態でもローカル保存直後に state.records へ即時反映される
        remote.heldFetchAccounts.insert("account-a")
        model.send(.createRequested(.part(F.oil, .periodicReplacement)))
        model.send(.saveRequested)
        await assertWaitUntil { model.state.records.count == 1 && model.state.draft == nil }
        XCTAssertTrue(model.state.isSyncing)

        remote.heldFetchAccounts.remove("account-a")
        remote.resumeFetch(for: "account-a", with: .success(model.state.records))
        await assertWaitUntil { model.state.phase == .idle && !model.state.isSyncing }

        // エディタ内で削除失敗 → editorFailureKey が設定され、phase は .editing
        let savedID = try XCTUnwrap(model.state.records.first?.id)
        model.send(.editRequested(savedID))
        model.send(.recordSelected(savedID))
        repo.holdsSave = true
        model.send(.deleteRequested(savedID))
        model.send(.confirmationAccepted)
        await assertWaitUntil { repo.isWaitingSave }
        repo.resumeSave(with: .failure(CocoaError(.fileWriteUnknown)))

        await assertWaitUntil {
            model.state.phase == .editing && model.state.editorFailureKey == "maintenance.error.delete"
        }
        XCTAssertNil(model.state.failureKey)

        // 再試行で削除成功 → 一覧・選択 ID が即時クリアされる
        model.send(.deleteRequested(savedID))
        model.send(.confirmationAccepted)
        await assertWaitUntil { model.state.records.isEmpty && model.state.phase == .idle }
        XCTAssertNil(model.state.selectedRecordID)
    }

    /// `MaintenancePersistenceFlow` の静的解決ヘルパーとローカル読込失敗時の遷移を検証します。
    ///
    /// 責務: `resolvedRecords`（DB 取得成功/nil フォールバック）、`resolvedSelectedRecordID`、ローカル読込失敗パスを確認します。
    func testPersistenceFlowHelpersAndLocalLoadFailure() async throws {
        let older = makeRecord(vehicleID: F.vehicleA, title: "Old", performedAt: F.date(2025, 1, 1))
        let newer = makeRecord(vehicleID: F.vehicleA, title: "New", performedAt: F.date(2025, 2, 1))
        var tombstone = older
        tombstone.deletedAt = F.date(2025, 3, 1)

        XCTAssertEqual(
            MaintenancePersistenceFlow.resolvedRecords(loaded: [newer], current: [older], savedRecord: older),
            [newer]
        )
        XCTAssertEqual(
            MaintenancePersistenceFlow.resolvedRecords(loaded: nil, current: [older], savedRecord: newer),
            [newer, older]
        )
        XCTAssertEqual(
            MaintenancePersistenceFlow.resolvedRecords(loaded: nil, current: [older, newer], savedRecord: tombstone),
            [newer]
        )

        XCTAssertEqual(
            MaintenancePersistenceFlow.resolvedSelectedRecordID(current: newer.id, records: [newer, older], deletedID: nil),
            newer.id
        )
        XCTAssertNil(
            MaintenancePersistenceFlow.resolvedSelectedRecordID(current: newer.id, records: [newer], deletedID: newer.id)
        )
        XCTAssertNil(
            MaintenancePersistenceFlow.resolvedSelectedRecordID(current: older.id, records: [newer], deletedID: nil)
        )

        // ローカル読込失敗時は phase == .failed + maintenance.error.load
        let repo = ControllableMaintenanceRepository()
        repo.heldReadAccounts.insert("account-fail")
        let model = makeModel(repository: repo, remote: ControllableMaintenanceRemoteStore())
        model.send(.accountIdentifierChanged("account-fail"))
        await assertWaitUntil { repo.isWaitingRead(for: "account-fail") }
        repo.resumeRead(for: "account-fail", with: .failure(CocoaError(.fileReadUnknown)))

        await assertWaitUntil {
            model.state.phase == .failed && model.state.failureKey == "maintenance.error.load"
        }
        XCTAssertFalse(model.state.isSyncing)

        // MaintenancePersistenceFlow の CancellationError マッピングを検証
        let cancelRepo = CancellingMaintenanceRepository()
        let cancelFlow = MaintenancePersistenceFlow(
            repository: cancelRepo,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: cancelRepo,
                remoteStore: ControllableMaintenanceRemoteStore(),
                photoStore: MaintenancePhotoRemoteStoreFake()
            )
        )
        let loadOutcome = await cancelFlow.loadLocalRecords(for: "acc")
        if case .cancelled = loadOutcome {} else { XCTFail("loadLocalRecords は .cancelled を返す必要があります") }

        let syncOutcome = await cancelFlow.synchronizeRecords(for: "acc")
        if case .cancelled = syncOutcome {} else { XCTFail("synchronizeRecords は .cancelled を返す必要があります") }

        let saveOutcome = await cancelFlow.saveDraft(MaintenanceEditorDraft(vehicleID: F.vehicleA), for: "acc", updatedAt: F.date(2025, 6, 1))
        if case .cancelled = saveOutcome {} else { XCTFail("saveDraft は .cancelled を返す必要があります") }
    }

    /// 現アカウントでの遠隔同期失敗時にフォールバック一覧・失敗フェーズ・同期エラーキーが設定され、回復時にクリアされることを検証します。
    ///
    /// 責務: `MaintenanceSyncCoordinator.applySyncFailure(fallback:)` の非編集時エラー遷移を確認します。
    func testRemoteSyncFailureReflectsFallbackAndSyncError() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let localRecord = makeRecord(vehicleID: F.vehicleA, title: "Local Fallback")
        repo.recordsByAccount["account-a"] = [localRecord]
        remote.recordsByAccount["account-a"] = [localRecord]
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }

        remote.fetchError = StubError.syncFailed
        model.send(.refreshRequested)
        await assertWaitUntil { model.state.phase == .failed && !model.state.isSyncing }

        XCTAssertEqual(model.state.failureKey, "maintenance.error.sync")
        XCTAssertNil(model.state.editorFailureKey)
        XCTAssertEqual(model.state.records, [localRecord])

        remote.fetchError = nil
        model.send(.refreshRequested)
        await assertWaitUntil { model.state.phase == .idle && !model.state.isSyncing }
        XCTAssertNil(model.state.failureKey)
    }

    /// 同期中に `refreshRequested` を再送しても二重起動せず、先行同期完了後に保留分が 1 回だけ実行されることを検証します。
    ///
    /// 責務: `MaintenanceSyncCoordinator.requestRefresh` の `state.isSyncing` 二重抑止と保留消化を確認します。
    func testRefreshWhileSyncingDefersAndRunsOnceAfterCompletion() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let r1 = makeRecord(vehicleID: F.vehicleA, title: "R1", performedAt: F.date(2025, 5, 1))
        let r2 = makeRecord(vehicleID: F.vehicleA, title: "R2", performedAt: F.date(2025, 5, 2))
        remote.recordsByAccount["account-a"] = [r1]
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }

        remote.heldFetchAccounts.insert("account-a")
        model.send(.refreshRequested)
        await assertWaitUntil { remote.isWaitingFetch(for: "account-a") && model.state.isSyncing }
        let countDuringSync = remote.fetchCount(for: "account-a")

        // 同期中の再要求は二重実行されず保留に回る
        model.send(.refreshRequested)
        await settle()
        XCTAssertEqual(remote.fetchCount(for: "account-a"), countDuringSync)
        XCTAssertTrue(model.state.isSyncing)

        // 先行同期を完了すると保留分が 1 回だけ走る
        remote.heldFetchAccounts.remove("account-a")
        remote.recordsByAccount["account-a"] = [r1, r2]
        remote.resumeFetch(for: "account-a", with: .success([r1]))
        await assertWaitUntil {
            remote.fetchCount(for: "account-a") == countDuringSync + 1 && !model.state.isSyncing && model.state.phase == .idle
        }
        XCTAssertEqual(model.state.records.map(\.id), [r2.id, r1.id])
    }

    /// 遠隔同期結果に選択中 `selectedRecordID` が含まれなくなった場合、自動的に `nil` へクリアされることを検証します。
    ///
    /// 責務: `MaintenanceSyncCoordinator.applySynchronizedRecords` の選択 ID 整合クリアを確認します。
    func testSyncClearsSelectedRecordIDWhenRemovedRemotely() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let r1 = makeRecord(vehicleID: F.vehicleA, title: "R1", performedAt: F.date(2025, 5, 1))
        let r2 = makeRecord(vehicleID: F.vehicleA, title: "R2", performedAt: F.date(2025, 5, 2))
        repo.recordsByAccount["account-a"] = [r1, r2]
        remote.recordsByAccount["account-a"] = [r1, r2]
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }

        model.send(.recordSelected(r1.id))
        XCTAssertEqual(model.state.selectedRecordID, r1.id)

        // 他端末で r1 が削除された状態を同期
        var tombstone = r1
        tombstone.deletedAt = F.date(2025, 6, 2)
        tombstone.updatedAt = F.date(2025, 6, 2)
        remote.recordsByAccount["account-a"] = [tombstone, r2]
        model.send(.refreshRequested)
        await assertWaitUntil { model.state.records.map(\.id) == [r2.id] && !model.state.isSyncing }

        XCTAssertNil(model.state.selectedRecordID)

        // 同期結果に含まれる選択 ID は維持される
        model.send(.recordSelected(r2.id))
        model.send(.refreshRequested)
        await assertWaitUntil { !model.state.isSyncing && model.state.phase == .idle }
        XCTAssertEqual(model.state.selectedRecordID, r2.id)
    }

    private func makeModel(
        repository: ControllableMaintenanceRepository,
        remote: ControllableMaintenanceRemoteStore,
        photoImporter: (any MaintenancePhotoImportPort)? = nil
    ) -> MaintenanceModel {
        MaintenanceModel(
            state: MaintenanceState(),
            repository: repository,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: repository,
                remoteStore: remote,
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: photoImporter ?? ControllableMaintenancePhotoImporter(),
            catalog: F.catalog(),
            now: { MaintenanceModelHarness.now },
            calendar: F.calendar
        )
    }

    private func makeRecord(
        vehicleID: VehicleID,
        title: String,
        performedAt: Date = F.date(2025, 5, 1)
    ) -> MaintenanceRecord {
        MaintenanceRecord(
            id: MaintenanceRecordID(),
            vehicleID: vehicleID,
            title: title,
            performedAt: performedAt,
            updatedAt: performedAt
        )
    }

    private func assertWaitUntil(
        _ message: String = "条件待機がタイムアウトしました。",
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async {
        for _ in 0..<Self.maximumYields {
            if condition() { return }
            await Task.yield()
        }
        XCTAssertTrue(condition(), message, file: file, line: line)
    }

    private func settle() async {
        for _ in 0..<30 {
            await Task.yield()
        }
    }
}

private nonisolated final class CancellingMaintenanceRepository: MaintenanceRecordRepository, @unchecked Sendable {
    func records(for _: String) async throws -> [MaintenanceRecord] { throw CancellationError() }
    func save(_: MaintenanceRecord, for _: String) async throws { throw CancellationError() }
    func replaceAll(_: [MaintenanceRecord], for _: String) async throws {}
}
