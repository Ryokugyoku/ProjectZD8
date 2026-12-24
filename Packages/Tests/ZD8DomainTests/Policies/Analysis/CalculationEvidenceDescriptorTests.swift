import Foundation
import XCTest
@testable import ZD8Domain

/// `CalculationEvidenceDescriptor` および `PIDReference` のメタデータ保持・16 進整形・不変更新を検証します。
final class CalculationEvidenceDescriptorTests: XCTestCase {
    /// 標準 PID・従来 `21/17`・拡張 PID（DID/CAN ヘッダー付き）の `hexCode` 整形を検証します。
    ///
    /// 責務: `01/5C` や `21/17` の既存形式を維持しつつ、`service == 0x22` / `pid > 0xFF` / `header != nil` で `formattedCode` へ切り替わることを確認します。
    func testPIDReferenceHexCodeFormatsStandardLegacyAndExtendedRequests() {
        let standardOil = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x5C),
            label: "obd.pid.01.5C.name"
        )
        let legacyATF = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x21, pid: 0x17),
            label: "obd.pid.21.17.name"
        )
        let extendedATF = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
            label: "obd.pid.22.10D2.name",
            definitionRevision: 4,
            masterSource: .cloudkitPublic
        )
        let extendedNoHeader = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x22, pid: 0x00A1),
            label: "obd.pid.22.00A1.name"
        )
        let largePIDOnly = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x1234),
            label: "obd.pid.01.1234.name"
        )
        let standardWithHeader = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x0C, header: 0x7E0),
            label: "obd.pid.01.0C.name"
        )

        XCTAssertEqual(standardOil.hexCode, "01/5C")
        XCTAssertNil(standardOil.definitionRevision)
        XCTAssertNil(standardOil.masterSource)
        XCTAssertEqual(legacyATF.hexCode, "21/17")
        XCTAssertEqual(extendedATF.hexCode, "7A3 / 22 10D2")
        XCTAssertEqual(extendedATF.definitionRevision, 4)
        XCTAssertEqual(extendedATF.masterSource, .cloudkitPublic)
        XCTAssertEqual(extendedNoHeader.hexCode, "22 00A1")
        XCTAssertEqual(largePIDOnly.hexCode, "01 1234")
        XCTAssertEqual(standardWithHeader.hexCode, "7E0 / 01 0C")
    }

    /// `withDefinitionMetadata(revision:masterSource:)` の補完と既存値維持を検証します。
    ///
    /// 責務: 新しい値がある場合は上書き補完し、`nil` 指定時は既存メタデータを保持することを確認します。
    func testWithDefinitionMetadataUpdatesAndPreservesFallbackValues() {
        let initial = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
            label: "obd.pid.atf",
            definitionRevision: 2,
            masterSource: .bundled
        )

        let overridden = initial.withDefinitionMetadata(revision: 5, masterSource: .cloudkitPublic)
        XCTAssertEqual(overridden.definitionRevision, 5)
        XCTAssertEqual(overridden.masterSource, .cloudkitPublic)
        XCTAssertEqual(overridden.request, initial.request)
        XCTAssertEqual(overridden.label, initial.label)

        let preserved = initial.withDefinitionMetadata(revision: nil, masterSource: nil)
        XCTAssertEqual(preserved, initial)

        let filledFromNil = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x5C),
            label: "obd.pid.01.5C.name"
        ).withDefinitionMetadata(revision: 3, masterSource: .bundled)
        XCTAssertEqual(filledFromNil.definitionRevision, 3)
        XCTAssertEqual(filledFromNil.masterSource, .bundled)
    }

    /// `updatingPIDReferences(_:)` と負の `sampleCount` 丸めを検証します。
    ///
    /// 責務: PID 参照変換時に抽出条件・しきい値・限界事項が不変保持され、負サンプル数が 0 に丸められることを確認します。
    func testUpdatingPIDReferencesPreservesDescriptorFieldsAndClampsSampleCount() {
        let ref = CalculationEvidenceDescriptor.PIDReference(
            request: OBDPIDRequest(service: 0x01, pid: 0x5C),
            label: "oil"
        )
        let threshold = CalculationEvidenceDescriptor.ReferenceThreshold(label: "warn", valueText: "120 °C")
        let descriptor = CalculationEvidenceDescriptor(
            title: "title.key",
            usedPIDs: [ref],
            usedWeatherMetrics: [.temperatureCelsius],
            extractionConditions: ["cond-1"],
            formulaExpression: "y = x",
            referenceThresholds: [threshold],
            sampleCount: -12,
            limitations: ["limit-1"]
        )

        XCTAssertEqual(descriptor.sampleCount, 0)

        let updated = descriptor.updatingPIDReferences { item in
            item.withDefinitionMetadata(revision: 7, masterSource: .cloudkitPublic)
        }

        XCTAssertEqual(updated.title, "title.key")
        XCTAssertEqual(updated.usedWeatherMetrics, [.temperatureCelsius])
        XCTAssertEqual(updated.extractionConditions, ["cond-1"])
        XCTAssertEqual(updated.formulaExpression, "y = x")
        XCTAssertEqual(updated.referenceThresholds, [threshold])
        XCTAssertEqual(updated.sampleCount, 0)
        XCTAssertEqual(updated.limitations, ["limit-1"])
        XCTAssertEqual(updated.usedPIDs.first?.definitionRevision, 7)
        XCTAssertEqual(updated.usedPIDs.first?.masterSource, .cloudkitPublic)
    }
}
