import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 後付け車両紐付けユースケースの CloudKit メタデータ再同期通知（`metadataNeedsSync`）を検証します。
@MainActor
final class AssignVehiclePhase6Tests: XCTestCase {
    /// 車両不明ログ紐付けで1件以上更新されたときのみ履歴変更とメタデータ同期の両方を1回通知します。
    ///
    /// 責務: `AssignVehicleToVehicleUnknownConnectionSessionsUseCase` が `assignedCount > 0` のときだけ `metadataNeedsSync` を呼ぶことを確認します。
    func testVehicleUnknownAssignNotifiesMetadataSyncOnlyWhenAssigned() throws {
        let repository = VehicleUnknownConnectionSessionRepositoryFake()
        let session = VehicleUnknownSessionFixture.session(startedAt: 100)
        repository.sessionsByAccount[VehicleUnknownSessionFixture.accountIdentifier] = [session]
        var historyCount = 0
        var metadataSyncCount = 0
        let useCase = AssignVehicleToVehicleUnknownConnectionSessionsUseCase(
            repository: repository,
            historyDidChange: { historyCount += 1 },
            metadataNeedsSync: { metadataSyncCount += 1 }
        )

        let assigned = try useCase.execute(
            vehicle: VehicleUnknownSessionFixture.vehicle,
            sessionIDs: [session.id],
            accountIdentifier: VehicleUnknownSessionFixture.accountIdentifier
        )
        let notAssigned = try useCase.execute(
            vehicle: VehicleUnknownSessionFixture.vehicle,
            sessionIDs: [ConnectionSessionID()],
            accountIdentifier: VehicleUnknownSessionFixture.accountIdentifier
        )

        XCTAssertEqual(assigned, 1)
        XCTAssertEqual(notAssigned, 0)
        XCTAssertEqual(historyCount, 1)
        XCTAssertEqual(metadataSyncCount, 1)
    }

    /// 車両不明ログ紐付けで保存先が失敗したときは `metadataNeedsSync` を呼びません。
    ///
    /// 責務: Repository エラー伝播時に同期通知が誤発火しないことを確認します。
    func testVehicleUnknownAssignDoesNotNotifyMetadataSyncOnFailure() {
        let repository = VehicleUnknownConnectionSessionRepositoryFake()
        repository.assignFailure = VehicleUnknownSessionTestError.storageFailed
        var metadataSyncCount = 0
        let useCase = AssignVehicleToVehicleUnknownConnectionSessionsUseCase(
            repository: repository,
            metadataNeedsSync: { metadataSyncCount += 1 }
        )

        XCTAssertThrowsError(
            try useCase.execute(
                vehicle: VehicleUnknownSessionFixture.vehicle,
                sessionIDs: [ConnectionSessionID()],
                accountIdentifier: VehicleUnknownSessionFixture.accountIdentifier
            )
        )
        XCTAssertEqual(metadataSyncCount, 0)
    }

    /// 観測VIN紐付けで1件以上更新されたときのみ `metadataNeedsSync` を1回通知します。
    ///
    /// 責務: `AssignVehicleToObservedVINConnectionSessionsUseCase` が `assignedCount > 0` で通知し、0件・空VINで通知しないことを確認します。
    func testObservedVINAssignNotifiesMetadataSyncOnlyWhenAssigned() throws {
        let repository = ObservedVINConnectionSessionRepositorySpy()
        var historyCount = 0
        var metadataSyncCount = 0
        let useCase = AssignVehicleToObservedVINConnectionSessionsUseCase(
            repository: repository,
            historyDidChange: { historyCount += 1 },
            metadataNeedsSync: { metadataSyncCount += 1 }
        )
        let validVehicle = VehicleProfile(id: VehicleID(), vin: "JF1ZD8ABC12345678", name: "BRZ")
        let emptyVINVehicle = VehicleProfile(id: VehicleID(), vin: " ", name: "Empty")

        repository.assignResult = 2
        let assigned = try useCase.execute(vehicle: validVehicle, accountIdentifier: "account")

        repository.assignResult = 0
        let zeroAssigned = try useCase.execute(vehicle: validVehicle, accountIdentifier: "account")

        repository.assignResult = 3
        let skippedEmptyVIN = try useCase.execute(vehicle: emptyVINVehicle, accountIdentifier: "account")

        XCTAssertEqual(assigned, 2)
        XCTAssertEqual(zeroAssigned, 0)
        XCTAssertEqual(skippedEmptyVIN, 0)
        XCTAssertEqual(historyCount, 1)
        XCTAssertEqual(metadataSyncCount, 1)
    }

    /// 観測VIN紐付けで保存先が失敗したときは `metadataNeedsSync` を呼びません。
    ///
    /// 責務: Repository エラー伝播時に同期通知が誤発火しないことを確認します。
    func testObservedVINAssignDoesNotNotifyMetadataSyncOnFailure() {
        let repository = ObservedVINConnectionSessionRepositorySpy()
        repository.failure = ConnectionSessionRepositoryError.unavailable
        var metadataSyncCount = 0
        let useCase = AssignVehicleToObservedVINConnectionSessionsUseCase(
            repository: repository,
            metadataNeedsSync: { metadataSyncCount += 1 }
        )
        let vehicle = VehicleProfile(id: VehicleID(), vin: "JF1ZD8ABC12345678", name: "BRZ")

        XCTAssertThrowsError(try useCase.execute(vehicle: vehicle, accountIdentifier: "account")) { error in
            XCTAssertEqual(error as? ConnectionSessionRepositoryError, .unavailable)
        }
        XCTAssertEqual(metadataSyncCount, 0)
    }
}
