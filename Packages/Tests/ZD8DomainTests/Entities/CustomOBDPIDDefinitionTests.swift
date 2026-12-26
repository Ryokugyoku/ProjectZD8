import Foundation
import XCTest
@testable import ZD8Domain

/// `CustomOBDPIDDefinition` の定数・既定値・ローカル定義生成・状態判定・Codable を検証します。
final class CustomOBDPIDDefinitionTests: XCTestCase {
    /// 定数とイニシャライザ既定値が契約通りであることを検証します。
    ///
    /// 責務: 固定 `nameKey`・予約 `sourceURI`・テキスト上限および初期状態フラグの既定値を確認します。
    func testConstantsAndDefaultInitializerValues() {
        XCTAssertEqual(CustomOBDPIDDefinition.defaultLocalNameKey, "obd.pid.custom.local")
        XCTAssertEqual(CustomOBDPIDDefinition.defaultLocalSourceURI, "projectzd8://custom-local")
        XCTAssertEqual(CustomOBDPIDDefinition.maxDisplayNameLength, 64)
        XCTAssertEqual(CustomOBDPIDDefinition.maxNotesLength, 280)

        let def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x01,
            pid: 0x5C,
            requiredByteCount: 1,
            formula: "A - 40",
            unit: "°C",
            minimumValue: -40,
            maximumValue: 215
        )
        let custom = CustomOBDPIDDefinition(
            accountIdentifier: "acc-001",
            definition: def,
            displayName: "Oil Temp"
        )

        XCTAssertNil(custom.vehicleID)
        XCTAssertEqual(custom.notes, "")
        XCTAssertEqual(custom.sampleHexPayload, [])
        XCTAssertTrue(custom.isDraft)
        XCTAssertEqual(custom.communitySubmissionStatus, .notSubmitted)
        XCTAssertNil(custom.communityRecordName)
        XCTAssertNil(custom.deletedAt)
        XCTAssertFalse(custom.isDeleted)
        XCTAssertTrue(custom.isSharedAcrossVehicles)
        XCTAssertFalse(custom.isPromotedToPublicMaster)
    }

    /// `makeLocalOBDPIDDefinition` が固定キー・予約URI・`.experimental`・`.localCustom` を強制することを検証します。
    ///
    /// 責務: 空白や `nil` の `sourceURI` が予約URIへフォールバックし、明示URIはトリム保持されることを確認します。
    func testMakeLocalOBDPIDDefinitionFixesContractFields() {
        let withNilURI = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            vehicleModelCode: "ZD8",
            canonicalMetricKey: "steering_angle",
            category: .electrical,
            transmissionType: .mt,
            modelYearFrom: 2022,
            modelYearTo: 2026,
            vinPrefix: "JF1ZD8",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            pollingTier: .high,
            sourceURI: nil,
            revision: 3
        )
        XCTAssertEqual(withNilURI.nameKey, CustomOBDPIDDefinition.defaultLocalNameKey)
        XCTAssertEqual(withNilURI.sourceURI, CustomOBDPIDDefinition.defaultLocalSourceURI)
        XCTAssertEqual(withNilURI.verificationStatus, .experimental)
        XCTAssertEqual(withNilURI.originKind, .localCustom)
        XCTAssertEqual(withNilURI.masterSource, .bundled)
        XCTAssertEqual(withNilURI.priority, 1)
        XCTAssertFalse(withNilURI.isDeprecated)
        XCTAssertEqual(withNilURI.header, 0x7B0)
        XCTAssertEqual(withNilURI.responseHeader, 0x7B8)
        XCTAssertEqual(withNilURI.vehicleModelCode, "ZD8")
        XCTAssertEqual(withNilURI.canonicalMetricKey, "steering_angle")
        XCTAssertEqual(withNilURI.category, .electrical)
        XCTAssertEqual(withNilURI.transmissionType, .mt)
        XCTAssertEqual(withNilURI.modelYearFrom, 2022)
        XCTAssertEqual(withNilURI.modelYearTo, 2026)
        XCTAssertEqual(withNilURI.vinPrefix, "JF1ZD8")
        XCTAssertEqual(withNilURI.pollingTier, .high)
        XCTAssertEqual(withNilURI.revision, 3)

        let withBlankURI = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x01,
            pid: 0x0C,
            requiredByteCount: nil,
            formula: nil,
            unit: "",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "  \n\t "
        )
        XCTAssertEqual(withBlankURI.sourceURI, CustomOBDPIDDefinition.defaultLocalSourceURI)

        let withExplicitURI = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x21,
            pid: 0x42,
            header: 0x7E0,
            vehicleModelCode: "ZN8",
            requiredByteCount: 1,
            formula: "A",
            unit: "kPa",
            minimumValue: 0,
            maximumValue: 255,
            sourceURI: "  https://example.com/custom-ref  "
        )
        XCTAssertEqual(withExplicitURI.sourceURI, "https://example.com/custom-ref")
        XCTAssertEqual(withExplicitURI.nameKey, CustomOBDPIDDefinition.defaultLocalNameKey)
        XCTAssertEqual(withExplicitURI.verificationStatus, .experimental)
        XCTAssertEqual(withExplicitURI.originKind, .localCustom)
    }

    /// 論理削除・車両共有・公式昇格の各算出プロパティ境界を検証します。
    ///
    /// 責務: `deletedAt`・`vehicleID`・`communitySubmissionStatus` の状態遷移に応じた判定結果を確認します。
    func testLifecycleAndPromotionStateProperties() {
        let def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: "ZD8",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720
        )

        let vehicleScoped = CustomOBDPIDDefinition(
            accountIdentifier: "acc-001",
            vehicleID: VehicleID(),
            definition: def,
            displayName: "Steering",
            communitySubmissionStatus: .pending,
            deletedAt: Date(timeIntervalSince1970: 500)
        )
        XCTAssertTrue(vehicleScoped.isDeleted)
        XCTAssertFalse(vehicleScoped.isSharedAcrossVehicles)
        XCTAssertFalse(vehicleScoped.isPromotedToPublicMaster)

        for status in CommunitySubmissionStatus.allCases {
            let item = CustomOBDPIDDefinition(
                accountIdentifier: "acc-001",
                definition: def,
                displayName: "Steering",
                communitySubmissionStatus: status
            )
            XCTAssertEqual(item.isPromotedToPublicMaster, status == .approved)
        }
    }

    /// `CustomOBDPIDDefinition` の Codable 往復を検証します。
    ///
    /// 責務: 全プロパティが JSON エンコード・デコードで欠損なく保持されることを確認します。
    func testCodableRoundTrip() throws {
        let def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22,
            pid: 0x10D2,
            header: 0x7A3,
            responseHeader: 0x7AB,
            vehicleModelCode: "ZD8",
            requiredByteCount: 1,
            formula: "A - 40",
            unit: "°C",
            minimumValue: -40,
            maximumValue: 215
        )
        let original = CustomOBDPIDDefinition(
            id: UUID(uuidString: "11111111-2222-3333-4444-555555555555")!,
            accountIdentifier: "acc-xyz",
            vehicleID: VehicleID(rawValue: UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!),
            definition: def,
            displayName: "ATF Temp",
            notes: "Verified at idle",
            sampleHexPayload: [0x6E],
            isDraft: false,
            communitySubmissionStatus: .approved,
            communityRecordName: "csub-11111111-2222-3333-4444-555555555555",
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            deletedAt: nil
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CustomOBDPIDDefinition.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}
