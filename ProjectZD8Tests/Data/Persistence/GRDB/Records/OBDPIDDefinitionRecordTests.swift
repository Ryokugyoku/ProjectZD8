import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `OBDPIDDefinitionRecord` の列生成、正規化キー組み立て、および `makeDomainDefinition()` の境界を検証します。
final class OBDPIDDefinitionRecordTests: XCTestCase {
    /// 直接列指定イニシャライザが型式・VIN・ヘッダー・年式の正規化キーを正しく構築することを検証します。
    ///
    /// 責務: `definitionKey` 構成要素の正規化と全5系統カテゴリの `makeDomainDefinition()` 往復を確認します。
    func testDirectColumnInitializerNormalizesKeysAndRoundTripsCategories() throws {
        for category in OBDPIDCategory.allCases {
            let record = OBDPIDDefinitionRecord(
                service: 0x22,
                pid: 0x1029,
                header: 0x7B0,
                responseHeader: 0x7B8,
                vehicleModelCode: " zd8 ",
                canonicalMetricKey: "steering_angle",
                category: category.rawValue,
                transmissionType: OBDPIDTransmissionFilter.at.rawValue,
                modelYearFrom: 2022,
                modelYearTo: 2026,
                vinPrefix: " jf1 ",
                nameKey: "obd.pid.zd8.22.1029.name",
                requiredByteCount: 2,
                formula: "s16(A, B)",
                unit: "°",
                minimumValue: -720,
                maximumValue: 720,
                priority: 2,
                pollingTier: OBDPIDPollingTier.high.rawValue,
                verificationStatus: OBDPIDVerificationStatus.verified.rawValue,
                isDeprecated: false,
                masterSource: OBDPIDMasterSource.bundled.rawValue,
                sourceURI: "projectzd8://test",
                revision: 4
            )

            XCTAssertEqual(record.headerKey, 0x7B0)
            XCTAssertEqual(record.modelCodeKey, "ZD8")
            XCTAssertEqual(record.vinPrefixKey, "JF1")
            let expectedKeyParts = ["s34", "p4137", "h1968", "mZD8", "tAT", "yf2022", "yt2026", "vJF1"]
            XCTAssertEqual(record.definitionKey, expectedKeyParts.joined(separator: "-"))

            let domain = try XCTUnwrap(record.makeDomainDefinition())
            XCTAssertEqual(domain.category, category)
            XCTAssertEqual(domain.header, 0x7B0)
            XCTAssertEqual(domain.responseHeader, 0x7B8)
            XCTAssertEqual(domain.transmissionType, .at)
            XCTAssertEqual(domain.pollingTier, .high)
            XCTAssertEqual(domain.verificationStatus, .verified)
            XCTAssertEqual(domain.masterSource, .bundled)
        }
    }

    /// 任意項目が未指定の標準PIDレコードでフォールバック正規化キーと `nil` カテゴリが復元されることを検証します。
    ///
    /// 責務: `headerKey == -1`、`modelCodeKey == ""`、および未知カテゴリ文字列の `nil` フォールバックを確認します。
    func testStandardRecordDefaultsAndUnknownCategoryFallback() throws {
        let record = OBDPIDDefinitionRecord(
            service: 0x01,
            pid: 0x0C,
            category: "unknown_future_category",
            nameKey: "obd.pid.01.0C.name",
            requiredByteCount: 2,
            formula: "(A * 256 + B) / 4",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 16_383.75,
            sourceURI: "https://example.com/obd",
            revision: 1
        )

        XCTAssertEqual(record.headerKey, -1)
        XCTAssertEqual(record.modelCodeKey, "")
        XCTAssertEqual(record.modelYearFromKey, -1)
        XCTAssertEqual(record.modelYearToKey, -1)
        XCTAssertEqual(record.vinPrefixKey, "")

        let domain = try XCTUnwrap(record.makeDomainDefinition())
        XCTAssertNil(domain.header)
        XCTAssertNil(domain.responseHeader)
        XCTAssertNil(domain.category)
    }

    /// 範囲外の識別子・11bit超過ヘッダー・未知の列挙値を含むレコードで `makeDomainDefinition()` が `nil` を返すことを検証します。
    ///
    /// 責務: `service`・`pid`・`header`・`responseHeader`・各種 enum の異常系ガードを網羅します。
    func testMakeDomainDefinitionReturnsNilForInvalidIdentifiersAndEnums() {
        let invalidRecords: [OBDPIDDefinitionRecord] = [
            makeRecord(service: 256),
            makeRecord(service: -1),
            makeRecord(pid: 70_000),
            makeRecord(pid: -1),
            makeRecord(header: 0x800),
            makeRecord(header: -1),
            makeRecord(responseHeader: 0x800),
            makeRecord(responseHeader: -1),
            makeRecord(transmissionType: "cvt_unknown"),
            makeRecord(pollingTier: "ultra_fast"),
            makeRecord(verificationStatus: "unlisted"),
            makeRecord(masterSource: "external_unknown")
        ]

        for (index, record) in invalidRecords.enumerated() {
            XCTAssertNil(record.makeDomainDefinition(), "index \(index) should fail domain conversion")
        }
    }

    /// 異常系境界検証用の基本レコードを生成します。
    ///
    /// 責務: 1項目だけ異常値を差し替えた検証用 `OBDPIDDefinitionRecord` を返します。
    private func makeRecord(
        service: Int = 0x01,
        pid: Int = 0x0C,
        header: Int? = nil,
        responseHeader: Int? = nil,
        transmissionType: String = OBDPIDTransmissionFilter.any.rawValue,
        pollingTier: String = OBDPIDPollingTier.normal.rawValue,
        verificationStatus: String = OBDPIDVerificationStatus.verified.rawValue,
        masterSource: String = OBDPIDMasterSource.bundled.rawValue
    ) -> OBDPIDDefinitionRecord {
        OBDPIDDefinitionRecord(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            transmissionType: transmissionType,
            nameKey: "obd.pid.01.0C.name",
            requiredByteCount: 2,
            formula: "(A * 256 + B) / 4",
            unit: "rpm",
            minimumValue: 0,
            maximumValue: 16_383.75,
            pollingTier: pollingTier,
            verificationStatus: verificationStatus,
            masterSource: masterSource,
            sourceURI: "https://example.com/obd",
            revision: 1
        )
    }
}
