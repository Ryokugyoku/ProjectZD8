import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `UnavailableVehicleRepository` が全操作で `VehicleRepositoryError.unavailable` を送出することを検証します。
@MainActor
final class UnavailableVehicleRepositoryTests: XCTestCase {
    /// 全 6 操作が例外なく `.unavailable` を送出することを検証します。
    ///
    /// 責務: DB 利用不能代替が成功や空結果へ潰さず明示的に失敗することを確認します。
    func testAllOperationsThrowUnavailable() async {
        let repository = UnavailableVehicleRepository()
        let vehicle = VehicleProfile(vin: "JF1ZD8A11P9000001", name: "BRZ")

        await assertThrowsUnavailable { _ = try await repository.loadVehicles(for: "account") }
        await assertThrowsUnavailable { _ = try await repository.allVehiclesIncludingDeleted(for: "account") }
        await assertThrowsUnavailable { try await repository.saveVehicle(vehicle, for: "account") }
        await assertThrowsUnavailable { try await repository.replaceAll([vehicle], for: "account") }
        await assertThrowsUnavailable { try await repository.deleteVehicle(id: vehicle.id, for: "account") }
        await assertThrowsUnavailable { try await repository.deleteAllVehicles(for: "account") }
    }

    /// 非同期操作が `VehicleRepositoryError.unavailable` を送出することを検証します。
    ///
    /// 責務: 共通エラー型判定を簡潔に検証します。
    private func assertThrowsUnavailable(
        file: StaticString = #filePath,
        line: UInt = #line,
        operation: () async throws -> Void
    ) async {
        do {
            try await operation()
            XCTFail("VehicleRepositoryError.unavailable が送出される必要があります", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? VehicleRepositoryError, .unavailable, file: file, line: line)
        }
    }
}
