import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `UnavailableVehiclePIDMetricPreferenceRepository` の全操作が明示的エラーを返すことを検証します。
@MainActor
final class UnavailableVehiclePIDMetricPreferenceRepositoryTests: XCTestCase {
    /// 読込・保存・個別削除・一括削除のすべてが利用不能エラーを送出することを検証します。
    ///
    /// 責務: DB準備失敗時の代替境界が擬似成功せず全メソッドでエラーを返すことを確認します。
    func testAllOperationsThrowWhenUnavailable() {
        let repository = UnavailableVehiclePIDMetricPreferenceRepository()
        let vehicleID = VehicleID()
        let preference = CanonicalMetricPreference(
            vehicleID: vehicleID,
            canonicalMetricKey: "odometer",
            preferredRequest: OBDPIDRequest(service: 0x01, pid: 0xA6),
            updatedAt: Date(timeIntervalSince1970: 100)
        )

        XCTAssertThrowsError(try repository.preferences(for: vehicleID))
        XCTAssertThrowsError(try repository.savePreference(preference))
        XCTAssertThrowsError(try repository.deletePreference(for: "odometer", vehicleID: vehicleID))
        XCTAssertThrowsError(try repository.deletePreferences(for: vehicleID))
    }
}
