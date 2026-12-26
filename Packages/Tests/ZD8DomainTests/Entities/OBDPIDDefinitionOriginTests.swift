import Foundation
import XCTest
@testable import ZD8Domain

/// `OBDPIDDefinition` のデータ元（`originKind`）・配信元整合・表示優先度・Codable互換を検証します。
final class OBDPIDDefinitionOriginTests: XCTestCase {
    /// `masterSource` と `originKind` の許可・禁止全6組合せを検証します。
    ///
    /// 責務: `.bundled` は `.officialAdmin` のみ、`.cloudkitPublic` は `.officialAdmin`/`.communityApproved` のみ許可されることを確認します。
    func testMasterSourceAndOriginKindCombinations() {
        let expectations: [(OBDPIDMasterSource, OBDPIDOriginKind, Bool)] = [
            (.bundled, .officialAdmin, true),
            (.bundled, .communityApproved, false),
            (.bundled, .localCustom, false),
            (.cloudkitPublic, .officialAdmin, true),
            (.cloudkitPublic, .communityApproved, true),
            (.cloudkitPublic, .localCustom, false)
        ]

        for (masterSource, originKind, expected) in expectations {
            let def = makeDefinition(masterSource: masterSource, originKind: originKind)
            XCTAssertEqual(
                def.hasValidMasterSourceOriginCombination(),
                expected,
                "masterSource=\(masterSource), originKind=\(originKind)"
            )
        }
    }

    /// `originDisplayPriority` の全6組合せの数値と優先順位を検証します。
    ///
    /// 責務: 検証済み公式(40) > 検証済みコミュニティ(30) > 実験公式/コミュニティ(20) > 実験ローカル(10) > 検証済みローカル(0) を確認します。
    func testOriginDisplayPriorityOrderingAndValues() {
        let verifiedOfficial = makeDefinition(verificationStatus: .verified, originKind: .officialAdmin)
        let verifiedCommunity = makeDefinition(verificationStatus: .verified, originKind: .communityApproved)
        let experimentalOfficial = makeDefinition(verificationStatus: .experimental, originKind: .officialAdmin)
        let experimentalCommunity = makeDefinition(verificationStatus: .experimental, originKind: .communityApproved)
        let experimentalLocal = makeDefinition(verificationStatus: .experimental, originKind: .localCustom)
        let verifiedLocal = makeDefinition(verificationStatus: .verified, originKind: .localCustom)

        XCTAssertEqual(verifiedOfficial.originDisplayPriority, 40)
        XCTAssertEqual(verifiedCommunity.originDisplayPriority, 30)
        XCTAssertEqual(experimentalOfficial.originDisplayPriority, 20)
        XCTAssertEqual(experimentalCommunity.originDisplayPriority, 20)
        XCTAssertEqual(experimentalLocal.originDisplayPriority, 10)
        XCTAssertEqual(verifiedLocal.originDisplayPriority, 0)

        XCTAssertGreaterThan(verifiedOfficial.originDisplayPriority, verifiedCommunity.originDisplayPriority)
        XCTAssertGreaterThan(verifiedCommunity.originDisplayPriority, experimentalOfficial.originDisplayPriority)
        XCTAssertGreaterThan(experimentalCommunity.originDisplayPriority, experimentalLocal.originDisplayPriority)
        XCTAssertGreaterThan(experimentalLocal.originDisplayPriority, verifiedLocal.originDisplayPriority)
    }

    /// `OBDPIDDefinition.init` の `originKind` 既定値が `.officialAdmin` であることを検証します。
    ///
    /// 責務: 引数省略時の既定データ元が公式管理者定義になることを確認します。
    func testDefaultOriginKindIsOfficialAdmin() {
        let def = OBDPIDDefinition(
            service: 0x01,
            pid: 0x0C,
            nameKey: "obd.pid.01.0C.name",
            requiredByteCount: 2,
            formula: "(A * 256 + B) / 4",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 16383.75,
            sourceURI: "https://example.com/std",
            revision: 1
        )
        XCTAssertEqual(def.originKind, .officialAdmin)
    }

    /// `originKind` を含む `OBDPIDDefinition` の Codable 往復を検証します。
    ///
    /// 責務: 各 `masterSource` と `originKind` の組み合わせが JSON エンコード・デコードで保持されることを確認します。
    func testCodableRoundTripsAllOriginKinds() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()

        for originKind in OBDPIDOriginKind.allCases {
            let def = makeDefinition(masterSource: .cloudkitPublic, originKind: originKind)
            let data = try encoder.encode(def)
            let decoded = try decoder.decode(OBDPIDDefinition.self, from: data)
            XCTAssertEqual(decoded, def)
            XCTAssertEqual(decoded.originKind, originKind)
        }
    }

    /// `originKind` キーが欠損した旧 JSON から `.officialAdmin` として後方互換デコードできることを検証します。
    ///
    /// 責務: `originKind` 導入前の保存データをデコードした際に既定値 `.officialAdmin` へ補完されることを確認します。
    func testDecodesLegacyJSONWithoutOriginKindAsOfficialAdmin() throws {
        let def = makeDefinition(masterSource: .bundled, originKind: .officialAdmin)
        let encoded = try JSONEncoder().encode(def)
        var jsonObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        jsonObject.removeValue(forKey: "originKind")
        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)

        let decoded = try JSONDecoder().decode(OBDPIDDefinition.self, from: legacyData)
        XCTAssertEqual(decoded.originKind, .officialAdmin)
        XCTAssertEqual(decoded, def)
    }

    /// 属性列挙型（`OBDPIDMasterSource` / `OBDPIDOriginKind` / `CommunitySubmissionStatus`）の定義網羅と Codable を検証します。
    ///
    /// 責務: 全ケース数・Raw値・JSON往復が仕様と一致することを確認します。
    func testAttributeEnumsRawValuesAndCodable() throws {
        XCTAssertEqual(OBDPIDMasterSource.allCases, [.bundled, .cloudkitPublic])
        XCTAssertEqual(OBDPIDOriginKind.allCases, [.officialAdmin, .communityApproved, .localCustom])
        XCTAssertEqual(CommunitySubmissionStatus.allCases, [.notSubmitted, .pending, .approved, .rejected])

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for source in OBDPIDMasterSource.allCases {
            XCTAssertEqual(try decoder.decode(OBDPIDMasterSource.self, from: encoder.encode(source)), source)
        }
        for origin in OBDPIDOriginKind.allCases {
            XCTAssertEqual(try decoder.decode(OBDPIDOriginKind.self, from: encoder.encode(origin)), origin)
        }
        for status in CommunitySubmissionStatus.allCases {
            XCTAssertEqual(try decoder.decode(CommunitySubmissionStatus.self, from: encoder.encode(status)), status)
        }
    }

    private func makeDefinition(
        verificationStatus: OBDPIDVerificationStatus = .verified,
        masterSource: OBDPIDMasterSource = .bundled,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            vehicleModelCode: "ZD8",
            canonicalMetricKey: "steering_angle",
            nameKey: "obd.pid.zd8.steering",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            verificationStatus: verificationStatus,
            masterSource: masterSource,
            sourceURI: "https://example.com/zd8",
            revision: 1,
            originKind: originKind
        )
    }
}
