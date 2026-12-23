import XCTest
@testable import ZD8Domain

/// ZD8型式の国内識別子と海外VIN照合を検証します。
final class ZD8VehicleModelPolicyTests: XCTestCase {
    /// 国内型式接頭辞とJF1ZD VINだけを受理します。
    ///
    /// 責務: ZD8専用PIDが他車種へ適用されない識別境界を確認します。
    func testMatchesOnlyZD8Identifiers() {
        let policy = ZD8VehicleModelPolicy()

        XCTAssertTrue(policy.matches("ZD8-012345"))
        XCTAssertTrue(policy.matches("JF1ZD8ABCDEF12345"))
        XCTAssertFalse(policy.matches("ZN8-012345"))
        XCTAssertFalse(policy.matches("JF1ZC6ABCDEF12345"))
        XCTAssertFalse(policy.matches(nil))
    }

    /// 登録車両プロフィールの VIN または OBD 識別子のいずれかで ZD8 を判定します。
    ///
    /// 責務: VIN が空または別形式でも `obdIdentifier` が ZD8 なら一致することを確認します。
    func testMatchesVehicleProfileByVINOrOBDIdentifier() {
        let policy = ZD8VehicleModelPolicy()

        XCTAssertTrue(policy.matches(VehicleProfile(vin: "JF1ZD8A11P9000001", name: "VIN Match")))
        XCTAssertTrue(policy.matches(VehicleProfile(vin: "", obdIdentifier: "zd8-001", name: "OBD Match")))
        XCTAssertFalse(policy.matches(VehicleProfile(vin: "ZN8-0001", obdIdentifier: "ZN8-ECU", name: "Other")))
        XCTAssertFalse(policy.matches(VehicleProfile(vin: "ZN8-0001", obdIdentifier: nil, name: "UserInput", modelCode: "ZD8")))
    }
}
