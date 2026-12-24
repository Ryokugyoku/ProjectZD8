import Foundation
import XCTest
@testable import ZD8Domain

/// `OBDPIDSample` の拡張フィールド保持と識別子・等値性を検証します。
final class OBDPIDSampleTests: XCTestCase {
    /// 既定値（`.verified`, `rawPayload: nil`, `category: nil`）と拡張値（`.experimental`, `rawPayload` 保持）を検証します。
    ///
    /// 責務: `OBDPIDSample` が3段解決カテゴリ・検証状態・生バイト列を損失なく保持することを確認します。
    func testInitializerStoresDefaultAndExtendedFields() {
        let request = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let observedAt = Date(timeIntervalSince1970: 1_700_000_100)

        let verified = OBDPIDSample(
            request: request,
            nameKey: "obd.pid.zd8.atf.name",
            value: 88.5,
            unit: "°C",
            observedAt: observedAt
        )
        XCTAssertEqual(verified.id, request)
        XCTAssertEqual(verified.verificationStatus, .verified)
        XCTAssertNil(verified.rawPayload)
        XCTAssertNil(verified.category)
        XCTAssertNil(verified.canonicalMetricKey)

        let experimental = OBDPIDSample(
            request: request,
            nameKey: "obd.pid.zd8.atf.name",
            value: 88.5,
            unit: "raw",
            vehicleModelCode: "ZD8",
            canonicalMetricKey: "at_fluid_temperature",
            category: .thermalManagement,
            verificationStatus: .experimental,
            rawPayload: [0x62, 0x10, 0xD2, 0x80],
            observedAt: observedAt,
            summaryKey: "s",
            highValueKey: "h",
            lowValueKey: "l",
            correlationKey: "c"
        )
        XCTAssertEqual(experimental.category, .thermalManagement)
        XCTAssertEqual(experimental.verificationStatus, .experimental)
        XCTAssertEqual(experimental.rawPayload, [0x62, 0x10, 0xD2, 0x80])
        XCTAssertEqual(experimental.vehicleModelCode, "ZD8")
        XCTAssertEqual(experimental.canonicalMetricKey, "at_fluid_temperature")
        XCTAssertNotEqual(verified, experimental)
    }
}
