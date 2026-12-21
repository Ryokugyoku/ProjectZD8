import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MaintenanceModel` のアカウント切替時状態初期化・タスクキャンセル・世代管理を検証します。
@MainActor
final class MaintenanceModelTests: XCTestCase {
    private typealias F = MaintenanceTestFixtures
    private static let maximumYields = 2_000

    /// アカウント切替・サインアウト・空文字正規化で車両・選択・走行距離・記録がすべて初期化されることを検証します。
    ///
    /// 責務: `vehicles` / `selectedVehicleID` / `odometerReadings` / `records` / `dueStatuses` / `draft` が引き継がれず、
    /// 空文字 `""` が `nil` 正規化され、同一識別子再送では初期化されないことを確認します。
    func testAccountSwitchResetsStateCompletelyAndNormalizesEmptyString() async throws {
        let repo = ControllableMaintenanceRepository()
        let remote = ControllableMaintenanceRemoteStore()
        let recordA = F.record(
            vehicle: F.vehicleA,
            at: F.date(2025, 1, 1),
            odometer: 10_000,
            items: [F.item(F.tires)]
        )
        repo.recordsByAccount["account-a"] = [recordA]
        let model = makeModel(repository: repo, remote: remote)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "BRZ-A")]))
        model.send(.vehicleSelected(F.vehicleA))
        model.send(.odometerReadingsChanged([F.vehicleA: 12_345]))
        model.send(.areaFilterChanged("engine"))
        model.send(.createRequested(.part(F.oil, .periodicReplacement)))

        XCTAssertEqual(model.state.vehicles.map(\.id), [F.vehicleA])
        XCTAssertEqual(model.state.selectedVehicleID, F.vehicleA)
        XCTAssertEqual(model.state.odometerReadings, [F.vehicleA: 12_345])
        XCTAssertFalse(model.state.dueStatuses.isEmpty)
        XCTAssertNotNil(model.state.draft)

        model.send(.accountIdentifierChanged("account-a"))
        XCTAssertEqual(model.state.vehicles.map(\.id), [F.vehicleA])
        XCTAssertEqual(model.state.selectedVehicleID, F.vehicleA)
        XCTAssertEqual(model.state.odometerReadings, [F.vehicleA: 12_345])
        XCTAssertNotNil(model.state.draft)

        let recordB = makeRecord(vehicleID: F.vehicleB, title: "account-b tire")
        repo.recordsByAccount["account-b"] = [recordB]
        model.send(.accountIdentifierChanged("account-b"))

        XCTAssertTrue(model.state.vehicles.isEmpty)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertTrue(model.state.odometerReadings.isEmpty)
        XCTAssertTrue(model.state.records.isEmpty)
        XCTAssertTrue(model.state.dueStatuses.isEmpty)
        XCTAssertNil(model.state.draft)
        XCTAssertNil(model.state.areaFilter)
        XCTAssertFalse(model.state.catalog.areas.isEmpty)

        await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
        XCTAssertEqual(model.state.records.map(\.title), ["account-b tire"])

        let loadCallsBeforeEmpty = repo.loadCalls(for: "")
        model.send(.accountIdentifierChanged(""))
        await settle()

        XCTAssertEqual(repo.loadCalls(for: ""), loadCallsBeforeEmpty)
        XCTAssertTrue(model.state.records.isEmpty)
        XCTAssertTrue(model.state.vehicles.isEmpty)
        XCTAssertNil(model.state.selectedVehicleID)
        XCTAssertTrue(model.state.odometerReadings.isEmpty)
        XCTAssertNil(model.state.lastSynchronizedAt)
    }

    /// `syncTask` 実行中のアカウント切替で旧世代のローカル読込・クラウド同期の遅延応答やエラーが新状態を汚染しないことを検証します。
    ///
    /// 責務: `loadLocalThenSynchronize` と `synchronizeRecords` の遅延成功・遅延失敗が新アカウント状態を上書きしないことを確認します。
    func testAccountSwitchCancelsSyncTaskAndIgnoresStaleSyncOutcomes() async throws {
        let oldRecord = makeRecord(vehicleID: F.vehicleA, title: "old")
        let newRecord = makeRecord(vehicleID: F.vehicleB, title: "new")

        for outcome: Result<[MaintenanceRecord], Error> in [.success([oldRecord]), .failure(CocoaError(.fileReadUnknown))] {
            let repo = ControllableMaintenanceRepository()
            repo.heldReadAccounts.insert("account-a")
            repo.recordsByAccount["account-b"] = [newRecord]
            let model = makeModel(repository: repo, remote: ControllableMaintenanceRemoteStore())

            model.send(.accountIdentifierChanged("account-a"))
            await assertWaitUntil { repo.isWaitingRead(for: "account-a") }

            model.send(.accountIdentifierChanged("account-b"))
            await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
            XCTAssertEqual(model.state.records.map(\.title), ["new"])

            repo.resumeRead(for: "account-a", with: outcome)
            await settle()

            XCTAssertEqual(model.state.records.map(\.title), ["new"])
            XCTAssertEqual(model.state.phase, .idle)
            XCTAssertNil(model.state.failureKey)
        }

        for outcome: Result<[MaintenanceRecord], Error> in [.success([oldRecord]), .failure(CocoaError(.fileReadUnknown))] {
            let repo = ControllableMaintenanceRepository()
            let remote = ControllableMaintenanceRemoteStore()
            remote.heldFetchAccounts.insert("account-a")
            repo.recordsByAccount["account-b"] = [newRecord]
            let model = makeModel(repository: repo, remote: remote)

            model.send(.accountIdentifierChanged("account-a"))
            await assertWaitUntil { remote.isWaitingFetch(for: "account-a") }

            model.send(.accountIdentifierChanged("account-b"))
            await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }

            remote.resumeFetch(for: "account-a", with: outcome)
            await settle()

            XCTAssertEqual(model.state.records.map(\.title), ["new"])
            XCTAssertEqual(model.state.phase, .idle)
            XCTAssertNil(model.state.failureKey)
        }
    }

    /// `mutationTask`（保存・削除）実行中のアカウント切替で旧世代の遅延結果・失敗が新状態を汚染しないことを検証します。
    ///
    /// 責務: `saveDraft` と `deleteRecord` の遅延完了・失敗が新アカウントの `records` や `failureKey` を書き換えないことを確認します。
    func testAccountSwitchCancelsSaveAndDeleteTasksWithoutPollutingNewAccount() async throws {
        let oldRecord = makeRecord(vehicleID: F.vehicleA, title: "old-record")
        let newRecord = makeRecord(vehicleID: F.vehicleB, title: "new-record")

        for isDelete in [false, true] {
            for shouldFail in [false, true] {
                let repo = ControllableMaintenanceRepository()
                repo.recordsByAccount["account-a"] = [oldRecord]
                repo.recordsByAccount["account-b"] = [newRecord]
                let model = makeModel(repository: repo, remote: ControllableMaintenanceRemoteStore())

                model.send(.accountIdentifierChanged("account-a"))
                await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }
                model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "A")]))

                repo.holdsSave = true
                if isDelete {
                    model.send(.deleteRequested(oldRecord.id))
                    model.send(.confirmationAccepted)
                } else {
                    model.send(.createRequested(.part(F.oil, .periodicReplacement)))
                    model.send(.saveRequested)
                }
                await assertWaitUntil { repo.isWaitingSave }

                model.send(.accountIdentifierChanged("account-b"))
                await assertWaitUntil { model.state.lastSynchronizedAt != nil && model.state.phase == .idle }

                repo.resumeSave(with: shouldFail ? .failure(CocoaError(.fileWriteUnknown)) : .success(()))
                await settle()

                XCTAssertEqual(model.state.records.map(\.title), ["new-record"])
                XCTAssertEqual(model.state.phase, .idle)
                XCTAssertNil(model.state.failureKey)
            }
        }
    }

    /// `photoImportTask` がアカウント切替・破棄確定・編集終了・保存成功・連続選択時にキャンセルされることを検証します。
    ///
    /// 責務: 進行中の写真読込の遅延結果やエラーが、切替後や編集終了後の状態を汚染しないことを確認します。
    func testPhotoImportTaskCancelsAcrossAccountSwitchDiscardAndSave() async throws {
        let url1 = URL(fileURLWithPath: "/tmp/m1.jpg")
        let url2 = URL(fileURLWithPath: "/tmp/m2.jpg")

        for outcome: Result<Data, Error> in [.success(Data([0xAA])), .failure(CocoaError(.fileReadUnknown))] {
            let repo = ControllableMaintenanceRepository()
            let importer = ControllableMaintenancePhotoImporter()
            importer.holds = true
            let model = makeModel(repository: repo, remote: ControllableMaintenanceRemoteStore(), photoImporter: importer)

            model.send(.accountIdentifierChanged("account-a"))
            await assertWaitUntil { model.state.lastSynchronizedAt != nil }
            model.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "A")]))
            model.send(.createRequested(.part(F.oil, .periodicReplacement)))
            model.send(.photoSelected(url1))
            await assertWaitUntil { importer.pendingCount == 1 }

            model.send(.accountIdentifierChanged("account-b"))
            await assertWaitUntil { model.state.lastSynchronizedAt != nil }
            importer.resumeOldest(with: outcome)
            await settle()

            XCTAssertNil(model.state.draft)
            XCTAssertNil(model.state.failureKey)
        }

        let repo2 = ControllableMaintenanceRepository()
        let importer2 = ControllableMaintenancePhotoImporter()
        importer2.holds = true
        let model2 = makeModel(repository: repo2, remote: ControllableMaintenanceRemoteStore(), photoImporter: importer2)
        model2.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model2.state.lastSynchronizedAt != nil }
        model2.send(.vehiclesChanged([VehicleProfile(id: F.vehicleA, vin: "VIN-A", name: "A")]))
        model2.send(.createRequested(.part(F.oil, .periodicReplacement)))

        model2.send(.photoSelected(url1))
        await assertWaitUntil { importer2.pendingCount == 1 }
        model2.send(.photoSelected(url2))
        await assertWaitUntil { importer2.pendingCount == 2 }

        importer2.resume(at: url2, with: .success(Data([0x22])))
        await assertWaitUntil { model2.state.draft?.photos.map(\.data) == [Data([0x22])] }
        importer2.resume(at: url1, with: .success(Data([0x11])))
        await settle()
        XCTAssertEqual(model2.state.draft?.photos.map(\.data), [Data([0x22])])
        XCTAssertNil(model2.state.failureKey)

        model2.send(.photoSelected(url1))
        await assertWaitUntil { importer2.pendingCount == 1 }
        model2.send(.editingCancelled)
        model2.send(.confirmationAccepted)
        importer2.resumeOldest(with: .failure(CocoaError(.fileReadUnknown)))
        await settle()
        XCTAssertNil(model2.state.failureKey)

        model2.send(.createRequested(.part(F.oil, .periodicReplacement)))
        model2.send(.photoSelected(url1))
        await assertWaitUntil { importer2.pendingCount == 1 }
        model2.send(.saveRequested)
        await assertWaitUntil { model2.state.draft == nil && model2.state.phase == .idle }
        importer2.resumeOldest(with: .failure(CocoaError(.fileReadUnknown)))
        await settle()
        XCTAssertNil(model2.state.failureKey)
    }

    private func makeModel(
        repository: ControllableMaintenanceRepository,
        remote: ControllableMaintenanceRemoteStore,
        photoImporter: (any MaintenancePhotoImportPort)? = nil
    ) -> MaintenanceModel {
        let resolvedImporter = photoImporter ?? ControllableMaintenancePhotoImporter()
        return MaintenanceModel(
            state: MaintenanceState(),
            repository: repository,
            synchronize: SynchronizeMaintenanceRecordsUseCase(
                localRepository: repository,
                remoteStore: remote,
                photoStore: MaintenancePhotoRemoteStoreFake()
            ),
            photoImporter: resolvedImporter,
            catalog: F.catalog(),
            now: { MaintenanceModelHarness.now },
            calendar: F.calendar
        )
    }

    private func makeRecord(vehicleID: VehicleID, title: String) -> MaintenanceRecord {
        MaintenanceRecord(
            id: MaintenanceRecordID(),
            vehicleID: vehicleID,
            title: title,
            performedAt: F.date(2025, 5, 1),
            updatedAt: F.date(2025, 5, 1)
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
        for _ in 0..<20 {
            await Task.yield()
        }
    }
}
