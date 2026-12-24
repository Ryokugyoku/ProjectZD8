import Foundation
import XCTest
@testable import ZD8Domain

/// `CanonicalMetricPreference` の値生成・空白トリム正規化・型変換を検証します。
final class CanonicalMetricPreferenceTests: XCTestCase {
    /// `UUID` 版と `VehicleID` 版の両イニシャライザが同値に初期化し、キーの前後空白を除去することを検証します。
    ///
    /// 責務: `CanonicalMetricPreference` が車両識別子・正規化キー・優先要求を不変保持することを確認します。
    func testInitializersTrimCanonicalKeyAndExposeTypedVehicleID() {
        let uuid = UUID()
        let vehicleID = VehicleID(rawValue: uuid)
        let request = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let date = Date(timeIntervalSince1970: 1_700_000_000)

        let fromUUID = CanonicalMetricPreference(
            vehicleID: uuid,
            canonicalMetricKey: "  at_fluid_temperature \n",
            preferredRequest: request,
            updatedAt: date
        )
        let fromTyped = CanonicalMetricPreference(
            vehicleID: vehicleID,
            canonicalMetricKey: "at_fluid_temperature",
            preferredRequest: request,
            updatedAt: date
        )

        XCTAssertEqual(fromUUID, fromTyped)
        XCTAssertEqual(fromUUID.vehicleID, uuid)
        XCTAssertEqual(fromUUID.typedVehicleID, vehicleID)
        XCTAssertEqual(fromUUID.canonicalMetricKey, "at_fluid_temperature")
        XCTAssertEqual(fromUUID.preferredRequest, request)
        XCTAssertEqual(fromUUID.updatedAt, date)
    }
}
