import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` のアカウント切替時タスクキャンセルと世代管理による状態非汚染を検証します。
@MainActor
final class VehicleManagementModelAccountSwitchTests: XCTestCase {
    /// 待機の上限回数です。実時間は待たずに `Task.yield()` で完了を待ちます。
    private static let maximumYields = 2_000

    /// アカウント切替時の空文字正規化・同一識別子維持・全状態初期化を検証します。
    ///
    /// 責務: 同一アカウント再送で維持、空文字送信で `nil` 正規化・状態クリアされることを確認します。
    func testAccountActivationNormalizesEmptyStringAndPreservesSameAccount() async throws {
        let repo = ControllableVehicleRepository()
        let vehicleA = makeVehicle(vin: "VIN-A", name: "BRZ-A")
        repo.vehiclesByAccount["account-a"] = [vehicleA]
        let model = makeModel(repository: repo)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.hasLoadedVehicles }
        XCTAssertEqual(model.state.vehicles, [vehicleA])

        model.send(.accountIdentifierChanged("account-a"))
        await settle()
        XCTAssertEqual(repo.loadCalls, ["account-a"])
        XCTAssertEqual(model.state.vehicles, [vehicleA])

        model.send(.accountIdentifierChanged(""))
        await settle()
        XCTAssertEqual(model.state, VehicleManagementState())
        XCTAssertEqual(repo.loadCalls, ["account-a"])
    }

    /// `loadTask` 実行中のアカウント切替で旧世代の遅延応答やエラーが新アカウント状態を上書きしないことを検証します。
    ///
    /// 責務: 旧 `loadVehicles` の遅延配列・失敗がいずれも新アカウントの一覧と段階を汚染しないことを確認します。
    func testAccountSwitchCancelsLoadTaskAndIgnoresStaleLoadOutcomes() async throws {
        let oldVehicle = makeVehicle(vin: "VIN-OLD", name: "Old")
        let newVehicle = makeVehicle(vin: "VIN-NEW", name: "New")
        let outcomes: [Result<[VehicleProfile], Error>] = [
            .success([oldVehicle]),
            .failure(CocoaError(.fileReadUnknown))
        ]
        for outcome in outcomes {
            let repo = ControllableVehicleRepository()
            repo.heldLoadAccounts.insert("account-a")
            repo.vehiclesByAccount["account-b"] = [newVehicle]
            let model = makeModel(repository: repo)

            model.send(.accountIdentifierChanged("account-a"))
            await assertWaitUntil { repo.loadContinuation(for: "account-a") != nil }

            model.send(.accountIdentifierChanged("account-b"))
            await assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }
            XCTAssertEqual(model.state.vehicles, [newVehicle])

            repo.resumeLoad(for: "account-a", with: outcome)
            await settle()

            XCTAssertEqual(model.state.vehicles, [newVehicle])
            XCTAssertEqual(model.state.phase, .idle)
            XCTAssertNil(model.state.failureKey)
        }
    }

    /// `uploadTargetsTask` 実行中のアカウント切替で、ループ途中の残り車両の保存が停止されることを検証します。
    ///
    /// 責務: `startUploadTargets` の各反復にある `isCurrentAccount` により、2台目以降のバックグラウンド保存が呼ばれないことを確認します。
    func testAccountSwitchStopsUploadTargetsLoopBetweenVehicles() async throws {
        let repo = ControllableVehicleRepository()
        let first = makeVehicle(vin: "VIN-1", name: "First")
        let second = makeVehicle(vin: "VIN-2", name: "Second")
        let other = makeVehicle(vin: "VIN-OTHER", name: "Other")
        repo.vehiclesByAccount["account-a"] = [first, second]
        repo.vehiclesByAccount["account-b"] = [other]
        let model = makeModel(repository: repo)

        model.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }

        repo.vehiclesByAccount["account-a"] = []
        repo.holdsSave = true
        model.send(.refreshRequested)
        await assertWaitUntil { repo.saveContinuationsCount == 1 }
        XCTAssertEqual(repo.savedCalls.map(\.vehicleID), [first.id])

        model.send(.accountIdentifierChanged("account-b"))
        await assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }
        repo.resumeNextSave(with: .success(()))
        await settle()

        XCTAssertEqual(repo.savedCalls.map(\.vehicleID), [first.id])
        XCTAssertEqual(model.state.vehicles, [other])
    }

    /// `identificationTask` 実行中のアカウント切替で旧世代の識別成功・エラーが新アカウント状態を汚染しないことを検証します。
    ///
    /// 責務: `identifyVehicle` の遅延結果・失敗が破棄され、終了コールバック対称性も維持されることを確認します。
    func testAccountSwitchCancelsIdentificationTaskAndIgnoresStaleOutcome() async throws {
        let snapshot = VehicleIdentificationSnapshot(
            vin: "JF1ZD800000000001",
            obdIdentifier: nil,
            fields: [],
            rawResponses: [],
            observedAt: Date(timeIntervalSince1970: 100)
        )
        let outcomes: [Result<VehicleIdentificationSnapshot, Error>] = [
            .success(snapshot),
            .failure(VehicleIdentificationError.responseTimedOut)
        ]
        for outcome in outcomes {
            let repo = ControllableVehicleRepository()
            let idPort = ControllableVehicleIdentificationPort()
            idPort.holds = true
            var didEndCount = 0
            let model = makeModel(repository: repo, identificationPort: idPort, didEnd: { didEndCount += 1 })

            model.send(.accountIdentifierChanged("account-a"))
            await assertWaitUntil { model.state.hasLoadedVehicles }

            model.send(.identifyRequested(endpoint))
            await assertWaitUntil { idPort.isWaiting }

            model.send(.accountIdentifierChanged("account-b"))
            await assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }

            idPort.resume(with: outcome)
            await settle()

            XCTAssertEqual(model.state.phase, .idle)
            XCTAssertNil(model.state.connectionVehicle)
            XCTAssertNil(model.state.pendingIdentification)
            XCTAssertNil(model.state.failureKey)
            XCTAssertEqual(didEndCount, 1)
        }
    }

    /// `persistenceTask`（保存・削除）実行中のアカウント切替で旧世代の成功・エラーが新アカウント状態を汚染しないことを検証します。
    ///
    /// 責務: `save` と `delete` の遅延応答・失敗時リロードが新アカウントの状態を上書きしないことを確認します。
    func testAccountSwitchCancelsSaveAndDeleteTasksWithoutPollutingNewAccount() async throws {
        let oldVehicle = makeVehicle(vin: "VIN-OLD", name: "Old")
        let newVehicle = makeVehicle(vin: "VIN-NEW", name: "New")
        for isDelete in [false, true] {
            for shouldFail in [false, true] {
                let repo = ControllableVehicleRepository()
                repo.vehiclesByAccount["account-a"] = [oldVehicle]
                repo.vehiclesByAccount["account-b"] = [newVehicle]
                let sessionRepo = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
                let deleteUseCase = DeleteVehicleWithSessionsUseCase(
                    sessionRepository: sessionRepo,
                    localSessionErasureRepository: sessionRepo,
                    sessionTransferRepository: ConnectionSessionTransferRepositoryFake(),
                    vehicleRepository: repo
                )
                let model = makeModel(repository: repo, deleteUseCase: deleteUseCase)
                model.send(.accountIdentifierChanged("account-a"))
                await assertWaitUntil { model.state.hasLoadedVehicles }

                if isDelete {
                    repo.holdsDelete = true
                    model.send(.vehicleDeleted(oldVehicle.id))
                    await assertWaitUntil { repo.isWaitingDelete }
                } else {
                    repo.holdsSave = true
                    model.send(.vehicleSaved(oldVehicle))
                    await assertWaitUntil { repo.saveContinuationsCount == 1 }
                }

                model.send(.accountIdentifierChanged("account-b"))
                await assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }

                let error: Error = isDelete ? DeleteVehicleWithSessionsUseCase.Error.activeSession : CocoaError(.fileWriteUnknown)
                if isDelete {
                    repo.resumeDelete(with: shouldFail ? .failure(error) : .success(()))
                } else {
                    repo.resumeNextSave(with: shouldFail ? .failure(error) : .success(()))
                }
                await settle()

                XCTAssertEqual(model.state.vehicles, [newVehicle])
                XCTAssertEqual(model.state.phase, .idle)
                XCTAssertNil(model.state.failureKey)
            }
        }
    }

    /// `photoImportTask` がアカウント切替・再選択・編集キャンセル・保存確定時にキャンセルされ、旧結果や失敗を反映しないことを検証します。
    ///
    /// 責務: 全キャンセル経路で `photoImportTask` が破棄され、遅延写真データ・遅延エラーが状態を汚染しないことを確認します。
    func testPhotoImportTaskCancelsAcrossAccountSwitchReselectCancelAndSave() async throws {
        let vehicle = makeVehicle(vin: "VIN-A", name: "A")
        let url1 = URL(fileURLWithPath: "/tmp/photo1.jpg")
        let url2 = URL(fileURLWithPath: "/tmp/photo2.jpg")

        for outcome: Result<Data, Error> in [.success(Data([0xAA])), .failure(CocoaError(.fileReadUnknown))] {
            let repo = ControllableVehicleRepository()
            repo.vehiclesByAccount["account-a"] = [vehicle]
            let importer = ControllableVehiclePhotoImporter()
            importer.holds = true
            let model = makeModel(repository: repo, photoImporter: importer)
            model.send(.accountIdentifierChanged("account-a"))
            await assertWaitUntil { model.state.hasLoadedVehicles }
            model.send(.editRequested(vehicle.id))
            model.send(.photoSelected(url1))
            await assertWaitUntil { importer.pendingCount == 1 }

            model.send(.accountIdentifierChanged("account-b"))
            await assertWaitUntil { model.state.hasLoadedVehicles }
            importer.resumeOldest(with: outcome)
            await settle()

            XCTAssertNil(model.state.editingVehicle)
            XCTAssertNil(model.state.failureKey)
        }

        let repo2 = ControllableVehicleRepository()
        repo2.vehiclesByAccount["account-a"] = [vehicle]
        let importer2 = ControllableVehiclePhotoImporter()
        importer2.holds = true
        let model2 = makeModel(repository: repo2, photoImporter: importer2)
        model2.send(.accountIdentifierChanged("account-a"))
        await assertWaitUntil { model2.state.hasLoadedVehicles }
        model2.send(.editRequested(vehicle.id))
        model2.send(.photoSelected(url1))
        await assertWaitUntil { importer2.pendingCount == 1 }
        model2.send(.photoSelected(url2))
        await assertWaitUntil { importer2.pendingCount == 2 }

        importer2.resume(at: url2, with: .success(Data([0x22])))
        await assertWaitUntil { model2.state.editingVehicle?.photoData == Data([0x22]) }
        importer2.resume(at: url1, with: .success(Data([0x11])))
        await settle()
        XCTAssertEqual(model2.state.editingVehicle?.photoData, Data([0x22]))
        XCTAssertNil(model2.state.failureKey)

        model2.send(.photoSelected(url1))
        await assertWaitUntil { importer2.pendingCount == 1 }
        model2.send(.editCancelled)
        importer2.resumeOldest(with: .failure(CocoaError(.fileReadUnknown)))
        await settle()
        XCTAssertNil(model2.state.failureKey)

        model2.send(.editRequested(vehicle.id))
        model2.send(.photoSelected(url1))
        await assertWaitUntil { importer2.pendingCount == 1 }
        model2.send(.vehicleSaved(vehicle))
        await assertWaitUntil { model2.state.editingVehicle == nil }
        importer2.resumeOldest(with: .success(Data([0x99])))
        await settle()
        XCTAssertNil(model2.state.editingVehicle)
        XCTAssertNil(model2.state.failureKey)
    }

    private var endpoint: OBDConnectionEndpoint {
        .init(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "OBDLink EX")
    }

    private func makeVehicle(vin: String, name: String) -> VehicleProfile {
        VehicleProfile(vin: vin, name: name, updatedAt: Date(timeIntervalSince1970: 100))
    }

    private func makeModel(
        repository: ControllableVehicleRepository,
        identificationPort: (any VehicleIdentificationPort)? = nil,
        photoImporter: (any VehiclePhotoImportPort)? = nil,
        deleteUseCase: DeleteVehicleWithSessionsUseCase? = nil,
        didEnd: @escaping @MainActor () -> Void = {}
    ) -> VehicleManagementModel {
        let resolvedIDPort = identificationPort ?? DemoVehicleIdentificationAdapter()
        let resolvedPhotoImporter = photoImporter ?? ControllableVehiclePhotoImporter()
        return VehicleManagementModel(
            state: VehicleManagementState(),
            repository: repository,
            identifyForConnection: IdentifyVehicleForConnectionUseCase(identification: resolvedIDPort),
            photoImporter: resolvedPhotoImporter,
            deleteVehicleWithSessions: deleteUseCase,
            connectionIdentificationDidEnd: didEnd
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
