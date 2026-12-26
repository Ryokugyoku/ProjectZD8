import Foundation
import XCTest
@testable import ZD8Domain

/// 車両プロフィールの保存形式互換性を検証します。
@MainActor
final class VehicleProfileCodableTests: XCTestCase {
    /// OBD由来識別子追加前の保存データを復元します。
    ///
    /// 責務: `obdIdentifier` を持たない既存JSONが引き続き車両プロフィールへ復号できることを確認します。
    func testDecodesLegacyProfileWithoutOBDIdentifier() throws {
        let profile = try makeProfile(obdIdentifier: nil)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any]
        )
        object.removeValue(forKey: "obdIdentifier")

        let decoded = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONSerialization.data(withJSONObject: object)
        )

        XCTAssertEqual(decoded, profile)
        XCTAssertNil(decoded.obdIdentifier)
    }

    /// 非VINのOBD由来識別子を保存して復元します。
    ///
    /// 責務: VINを持たない登録車両のOBD由来識別子がCodable往復で保持されることを確認します。
    func testRoundTripsProfileWithOBDIdentifier() throws {
        let profile = try makeProfile(obdIdentifier: "ZD81234567")

        let decoded = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONEncoder().encode(profile)
        )

        XCTAssertEqual(decoded, profile)
        XCTAssertEqual(decoded.displayIdentifier, "ZD81234567")
    }

    /// `deletedAt` を持たない旧 JSON からの復号互換性と、削除墓石付きプロフィールの往復保持を検証します。
    ///
    /// 責務: `deletedAt` フィールド欠落時の `nil` 復号および削除日時の Codable 往復を確認します。
    func testDecodesLegacyJSONWithoutDeletedAtAndRoundTripsTombstone() throws {
        let legacyProfile = try makeProfile(obdIdentifier: nil)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(legacyProfile)) as? [String: Any]
        )
        object.removeValue(forKey: "deletedAt")

        let decodedLegacy = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        XCTAssertNil(decodedLegacy.deletedAt)
        XCTAssertEqual(decodedLegacy, legacyProfile)

        var tombstone = try makeProfile(obdIdentifier: nil)
        tombstone.deletedAt = Date(timeIntervalSince1970: 555)
        let decodedTombstone = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONEncoder().encode(tombstone)
        )
        XCTAssertEqual(decodedTombstone, tombstone)
        XCTAssertEqual(decodedTombstone.deletedAt, Date(timeIntervalSince1970: 555))
    }

    /// `modelCode` と `inspectionDueDate` 欠落 JSON の後方互換復号と設定済み値の往復保持を検証します。
    ///
    /// 責務: 新規追加フィールドを持たない旧 JSON から `nil` 復号され、設定済み値が往復一致することを確認します。
    func testDecodesLegacyJSONWithoutModelCodeAndInspectionDueDateAndRoundTripsValues() throws {
        let legacyProfile = try makeProfile(obdIdentifier: nil)
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(legacyProfile)) as? [String: Any]
        )
        object.removeValue(forKey: "modelCode")
        object.removeValue(forKey: "inspectionDueDate")

        let decodedLegacy = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        XCTAssertNil(decodedLegacy.modelCode)
        XCTAssertNil(decodedLegacy.inspectionDueDate)
        XCTAssertEqual(decodedLegacy, legacyProfile)

        var enriched = try makeProfile(obdIdentifier: nil)
        enriched.modelCode = "ZC6"
        enriched.inspectionDueDate = Date(timeIntervalSince1970: 1_798_761_600)
        let decodedEnriched = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONEncoder().encode(enriched)
        )
        XCTAssertEqual(decodedEnriched, enriched)
        XCTAssertEqual(decodedEnriched.modelCode, "ZC6")
        XCTAssertEqual(decodedEnriched.inspectionDueDate, Date(timeIntervalSince1970: 1_798_761_600))
    }

    /// `collectsExperimentalPIDs` の既定値 `false`、旧JSON後方互換復号、および `true` 往復保持を検証します。
    ///
    /// 責務: `collectsExperimentalPIDs` 欠落 JSON が `false` として復号され、`true` 設定時はそのまま往復一致することを確認します。
    func testCollectsExperimentalPIDsDefaultLegacyDecodeAndRoundTrip() throws {
        let defaultProfile = try makeProfile(obdIdentifier: nil)
        XCTAssertFalse(defaultProfile.collectsExperimentalPIDs)

        var legacyObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(defaultProfile)) as? [String: Any]
        )
        legacyObject.removeValue(forKey: "collectsExperimentalPIDs")
        let decodedLegacy = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONSerialization.data(withJSONObject: legacyObject)
        )
        XCTAssertFalse(decodedLegacy.collectsExperimentalPIDs)
        XCTAssertEqual(decodedLegacy, defaultProfile)

        var enabledProfile = try makeProfile(obdIdentifier: nil)
        enabledProfile.collectsExperimentalPIDs = true
        let decodedEnabled = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONEncoder().encode(enabledProfile)
        )
        XCTAssertTrue(decodedEnabled.collectsExperimentalPIDs)
        XCTAssertEqual(decodedEnabled, enabledProfile)
    }

    /// 固定値の車両プロフィールを生成します。
    ///
    /// 責務: 保存形式テストで比較する1台分の再現可能なプロフィールを生成します。
    /// - Parameter obdIdentifier: VINとは分離して保存するOBD由来識別子。
    /// - Returns: 固定日時と固定IDを持つテスト用プロフィール。
    /// - Throws: テスト用UUIDリテラルを生成できない場合の `XCTUnwrap` エラー。
    private func makeProfile(obdIdentifier: String?) throws -> VehicleProfile {
        VehicleProfile(
            id: VehicleID(rawValue: try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000001"))),
            vin: obdIdentifier == nil ? "1D4GP00R55B123456" : "",
            obdIdentifier: obdIdentifier,
            name: "テスト車両",
            updatedAt: Date(timeIntervalSince1970: 100)
        )
    }
}
