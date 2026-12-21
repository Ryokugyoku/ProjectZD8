import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 車両削除が関連セッションを全端末から先に除去することを検証します。
@MainActor
final class DeleteVehicleWithSessionsUseCaseTests: XCTestCase {
    private enum StubError: Error, Equatable {
        case syncFailed
    }

    private final class MaintenancePortSpy: VehicleMaintenanceCascadeDeletionPort {
        var onDelete: ((VehicleID, String, Date) -> Void)?
        var error: Error?
        func deleteMaintenanceRecords(forVehicleID vehicleID: VehicleID, accountIdentifier: String, deletedAt: Date) async throws {
            onDelete?(vehicleID, accountIdentifier, deletedAt)
            if let error { throw error }
        }
    }

    private final class PIDPortSpy: VehiclePIDCapabilityCascadeDeletionPort {
        var onDelete: ((VehicleID) -> Void)?
        var error: Error?
        func deleteCapabilities(for vehicleID: VehicleID) throws {
            onDelete?(vehicleID)
            if let error { throw error }
        }
    }

    private final class SyncRemoteStub: VehicleRemoteStore {
        var error: Error?
        var onFetch: (() -> Void)?
        func fetchCatalog(for accountIdentifier: String) async throws -> VehicleRemoteCatalogSnapshot {
            onFetch?()
            if let error { throw error }
            return VehicleRemoteCatalogSnapshot(vehicles: [], changeTag: nil)
        }
        func saveCatalog(_ vehicles: [VehicleProfile], expectedChangeTag: String?, for accountIdentifier: String) async throws {}
        func deleteAllVehicleData(for accountIdentifier: String) async throws {}
    }

    /// 対象車両の終了済みセッション・整備記録・PID設定・車両墓石・車両同期の安全順序を検証します。
    ///
    /// 責務: カスケード削除全体が「セッション → 整備 → PID設定 → 車両墓石 → 車両同期」の順で実行されることを確認します。
    func testExecuteCascadesMaintenancePIDAndSynchronizationInOrder() async throws {
        let vehicleID = VehicleID()
        let session = endedSession(vehicleID: vehicleID)
        let dependencies = VehicleDeletionDependenciesSpy(sessions: [session])
        var order: [String] = []
        let maintenance = MaintenancePortSpy()
        maintenance.onDelete = { id, account, _ in order.append("maintenance:\(id == vehicleID):\(account)") }
        let pid = PIDPortSpy()
        pid.onDelete = { id in order.append("pid:\(id == vehicleID)") }
        let remote = SyncRemoteStub()
        remote.onFetch = { order.append("sync:\(dependencies.events.count)") }
        let syncUseCase = SynchronizeVehiclesUseCase(localRepository: dependencies, remoteStore: remote)
        let useCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: dependencies,
            localSessionErasureRepository: dependencies,
            sessionTransferRepository: dependencies,
            vehicleRepository: dependencies,
            maintenanceCascadeDeletion: maintenance,
            pidCapabilityDeletion: pid,
            synchronizeVehicles: syncUseCase
        )

        try await useCase.execute(vehicleID: vehicleID, accountIdentifier: "account")

        XCTAssertEqual(dependencies.events, [.cloud(session.id), .local(session.id), .vehicle(vehicleID)])
        XCTAssertEqual(order, ["maintenance:true:account", "pid:true", "sync:3"])
    }

    /// 車両削除の最終段（CloudKit 車両同期）のみ失敗したとき、`Error.vehicleSynchronizationFailed` を送出することを検証します。
    ///
    /// 責務: ローカル墓石と関連データ削除後に同期だけ失敗した場合のエラー分類を確認します。
    func testExecuteThrowsVehicleSynchronizationFailedWhenFinalSyncFails() async {
        let vehicleID = VehicleID()
        let dependencies = VehicleDeletionDependenciesSpy(sessions: [])
        let remote = SyncRemoteStub()
        remote.error = StubError.syncFailed
        let useCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: dependencies,
            localSessionErasureRepository: dependencies,
            sessionTransferRepository: dependencies,
            vehicleRepository: dependencies,
            synchronizeVehicles: SynchronizeVehiclesUseCase(localRepository: dependencies, remoteStore: remote)
        )

        do {
            try await useCase.execute(vehicleID: vehicleID, accountIdentifier: "account")
            XCTFail("同期失敗時は vehicleSynchronizationFailed を送出する必要があります")
        } catch {
            XCTAssertEqual(error as? DeleteVehicleWithSessionsUseCase.Error, .vehicleSynchronizationFailed)
        }
        XCTAssertEqual(dependencies.events, [.vehicle(vehicleID)])
    }

    /// 対象車両の終了済みセッションだけをCloudKit、ローカル、車両の順で削除します。
    ///
    /// 責務: 車両一括削除が別車両を保持して必要な副作用順序を満たすことを確認します。
    func testExecuteDeletesOnlyTargetVehicleSessionsBeforeVehicle() async throws {
        let targetVehicleID = VehicleID()
        let otherVehicleID = VehicleID()
        let first = endedSession(vehicleID: targetVehicleID)
        let second = endedSession(vehicleID: targetVehicleID)
        let other = endedSession(vehicleID: otherVehicleID)
        let dependencies = VehicleDeletionDependenciesSpy(sessions: [first, other, second])
        let useCase = makeUseCase(dependencies: dependencies)

        try await useCase.execute(vehicleID: targetVehicleID, accountIdentifier: "account")

        XCTAssertEqual(
            dependencies.events,
            [
                .cloud(first.id), .local(first.id),
                .cloud(second.id), .local(second.id),
                .vehicle(targetVehicleID)
            ]
        )
    }

    /// 取得中セッションがある車両は一部データを消さずに削除を拒否します。
    ///
    /// 責務: 車両一括削除が取得中セッション検出時に全副作用を開始前停止することを確認します。
    func testExecuteRejectsVehicleWithActiveSessionBeforeAnyDeletion() async {
        let vehicleID = VehicleID()
        let active = ConnectionSession(
            accountIdentifier: "account",
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "BRZ", displayIdentifier: "test")
        )
        let dependencies = VehicleDeletionDependenciesSpy(sessions: [active])
        let useCase = makeUseCase(dependencies: dependencies)

        do {
            try await useCase.execute(vehicleID: vehicleID, accountIdentifier: "account")
            XCTFail("取得中セッションを持つ車両は削除に失敗する必要があります")
        } catch {
            XCTAssertEqual(error as? DeleteVehicleWithSessionsUseCase.Error, .activeSession)
        }
        XCTAssertTrue(dependencies.events.isEmpty)
    }

    /// 直列化クロージャ注入時はセッション読取から車両削除まで全体がその内側で実行されることを検証します。
    ///
    /// 責務: `performSynchronized` が全削除手順の前後を包んで排他協調することを確認します。
    func testExecuteRunsEntireDeletionInsidePerformSynchronized() async throws {
        let vehicleID = VehicleID()
        let session = endedSession(vehicleID: vehicleID)
        let dependencies = VehicleDeletionDependenciesSpy(sessions: [session])
        var trace: [String] = []
        let useCase = DeleteVehicleWithSessionsUseCase(
            sessionRepository: dependencies,
            localSessionErasureRepository: dependencies,
            sessionTransferRepository: dependencies,
            vehicleRepository: dependencies,
            performSynchronized: { operation in
                trace.append("enter:\(dependencies.readCount)")
                try await operation()
                trace.append("exit:\(dependencies.events.count)")
            }
        )

        try await useCase.execute(vehicleID: vehicleID, accountIdentifier: "account")

        XCTAssertEqual(trace, ["enter:0", "exit:3"])
        XCTAssertEqual(dependencies.readCount, 1)
        XCTAssertEqual(
            dependencies.events,
            [.cloud(session.id), .local(session.id), .vehicle(vehicleID)]
        )
    }

    /// 指定車両を持つ終了済みテストセッションを生成します。
    ///
    /// 責務: 1件の車両IDを車両一括削除可能な終了済みセッションへ変換します。
    /// - Parameter vehicleID: セッションへ関連付ける車両ID。
    /// - Returns: ユーザー切断で終了したテストセッション。
    private func endedSession(vehicleID: VehicleID) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account",
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "BRZ", displayIdentifier: "test")
        )
        session.endedAt = Date()
        session.endReason = .userDisconnected
        return session
    }

    /// 共通Spyを全永続化境界へ注入したテスト対象を生成します。
    ///
    /// 責務: 1件の副作用Spyを車両一括削除ユースケースの全境界へ結び付けます。
    /// - Parameter dependencies: セッションと車両の副作用を記録する共通Spy。
    /// - Returns: 削除順序を観測できる車両一括削除ユースケース。
    private func makeUseCase(dependencies: VehicleDeletionDependenciesSpy) -> DeleteVehicleWithSessionsUseCase {
        DeleteVehicleWithSessionsUseCase(
            sessionRepository: dependencies,
            localSessionErasureRepository: dependencies,
            sessionTransferRepository: dependencies,
            vehicleRepository: dependencies
        )
    }
}
