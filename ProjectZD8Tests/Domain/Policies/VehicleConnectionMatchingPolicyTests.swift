import XCTest
@testable import ProjectZD8

/// `VehicleConnectionMatchingPolicy` の識別子正規化・車両照合・型式コード判定を検証します。
final class VehicleConnectionMatchingPolicyTests: XCTestCase {
    private let policy = VehicleConnectionMatchingPolicy()
    private let fixedDate = Date(timeIntervalSince1970: 1_800_000_000)

    /// 識別子の前後空白除去・大文字化・空値除外を検証します。
    ///
    /// 責務: `normalizedIdentifier` の正規化規則と空値の `nil` 変換を確認します。
    func testNormalizedIdentifier() {
        XCTAssertEqual(policy.normalizedIdentifier("  jf1zd8a1000000001 \n"), "JF1ZD8A1000000001")
        XCTAssertEqual(policy.normalizedIdentifier("\t zd8-obd-01 "), "ZD8-OBD-01")
        XCTAssertNil(policy.normalizedIdentifier(nil))
        XCTAssertNil(policy.normalizedIdentifier(""))
        XCTAssertNil(policy.normalizedIdentifier("  \t\n "))
    }

    /// VIN一致が大文字小文字・前後空白を無視して成立し、VIN非空時はOBD識別子へフォールバックしないことを検証します。
    ///
    /// 責務: 同種識別子照合および並び順優先の一致規則を確認します。
    func testMatchVehicleByVIN() {
        let first = VehicleProfile(vin: "  jf1zd8a1000000001 ", obdIdentifier: "OBD-1", name: "BRZ First", updatedAt: fixedDate)
        let second = VehicleProfile(vin: "JF1ZD8A1000000001", obdIdentifier: "OBD-2", name: "BRZ Second", updatedAt: fixedDate)
        let other = VehicleProfile(vin: "", obdIdentifier: "WRONG-TARGET", name: "Other", updatedAt: fixedDate)

        let matched = policy.matchVehicle(vin: " jf1zd8a1000000001\n", obdIdentifier: "WRONG-TARGET", in: [other, first, second])
        XCTAssertEqual(matched?.id, first.id)

        let unmatched = policy.matchVehicle(vin: "JF1ZN8A1000000999", obdIdentifier: "WRONG-TARGET", in: [other, first])
        XCTAssertNil(unmatched)
    }

    /// VINが欠落または空白のみのとき、非VINのOBD識別子で大文字小文字・空白を無視して一致することを検証します。
    ///
    /// 責務: 非VIN車種の `obdIdentifier` 照合規則を確認します。
    func testMatchVehicleByOBDIdentifierWhenVINMissing() {
        let nonVIN = VehicleProfile(vin: "", obdIdentifier: " zd8-frame-001 ", name: "Non-VIN BRZ", updatedAt: fixedDate)
        let vinOnly = VehicleProfile(vin: "ZD8-FRAME-001", obdIdentifier: nil, name: "VIN Only", updatedAt: fixedDate)

        let matched = policy.matchVehicle(vin: "  ", obdIdentifier: " ZD8-FRAME-001\n", in: [vinOnly, nonVIN])
        XCTAssertEqual(matched?.id, nonVIN.id)

        XCTAssertNil(policy.matchVehicle(vin: nil, obdIdentifier: "   ", in: [vinOnly, nonVIN]))
    }

    /// `VehicleIdentificationSnapshot` 経由の照合が共通規則で動作することを検証します。
    ///
    /// 責務: 手動接続スナップショットに対する照合結果を確認します。
    func testMatchVehicleForSnapshot() {
        let vehicle = VehicleProfile(vin: "JF1ZD8TEST0000001", name: "My BRZ", updatedAt: fixedDate)
        let snapshot = VehicleIdentificationSnapshot(vin: " jf1zd8test0000001 ", obdIdentifier: nil, fields: [], observedAt: fixedDate)

        XCTAssertEqual(policy.matchVehicle(for: snapshot, in: [vehicle])?.id, vehicle.id)
    }

    /// 登録車両および観測スナップショット双方の識別子からZD8型式コードを判定することを検証します。
    ///
    /// 責務: `vehicle` と `identification` の各識別子に対して `ZD8` 判定および非該当時の `nil` を確認します。
    func testVehicleModelCodeResolution() {
        let zd8ByVIN = VehicleProfile(vin: "jf1zd8a0000000001", name: "BRZ", updatedAt: fixedDate)
        let zd8ByOBD = VehicleProfile(vin: "", obdIdentifier: "zd8-001", name: "BRZ Frame", updatedAt: fixedDate)
        let other = VehicleProfile(vin: "JN1AZ34D63M000001", obdIdentifier: "OTHER-01", name: "Other", updatedAt: fixedDate)
        let zd8Snapshot = VehicleIdentificationSnapshot(vin: nil, obdIdentifier: "ZD8-SNAP", fields: [], observedAt: fixedDate)
        let nonZD8Snapshot = VehicleIdentificationSnapshot(vin: "JTEST000000000001", obdIdentifier: "OTHER", fields: [], observedAt: fixedDate)

        XCTAssertEqual(policy.vehicleModelCode(vehicle: zd8ByVIN), ZD8VehicleModelPolicy.modelCode)
        XCTAssertEqual(policy.vehicleModelCode(vehicle: zd8ByOBD), ZD8VehicleModelPolicy.modelCode)
        XCTAssertEqual(policy.vehicleModelCode(vehicle: nil, identification: zd8Snapshot), ZD8VehicleModelPolicy.modelCode)
        XCTAssertEqual(policy.vehicleModelCode(vehicle: other, identification: zd8Snapshot), ZD8VehicleModelPolicy.modelCode)
        XCTAssertNil(policy.vehicleModelCode(vehicle: other, identification: nonZD8Snapshot))
        XCTAssertNil(policy.vehicleModelCode(vehicle: nil, identification: nil))
    }
}
