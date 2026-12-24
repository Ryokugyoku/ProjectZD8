import XCTest
import ZD8Domain
@testable import ProjectZD8

/// 実験的（`.experimental`）PID の表示制御・暫定生値・HEX バイト列整形を検証します。
@MainActor
final class LiveTelemetrySampleExperimentalPresentationTests: XCTestCase {
    private let enUS = Locale(identifier: "en_US")
    private let esES = Locale(identifier: "es_ES")

    /// `showsExperimentalPIDs == false` 時は実験的サンプルであってもバッジと HEX を出しません。
    ///
    /// 責務: 表示設定 OFF の境界でバッジ・HEX 非表示、単位そのまま、読み上げ文言が通常通りになることを確認します。
    func testHidesExperimentalBadgeAndHexWhenDisabled() {
        let sample = makeExperimentalSample(value: 2591, unit: "raw", rawPayload: [0x0A, 0x1F])
        let presentation = LiveTelemetrySampleExperimentalPresentation(
            sample: sample,
            showsExperimentalPIDs: false,
            locale: enUS
        )

        XCTAssertFalse(presentation.showsExperimentalBadge)
        XCTAssertEqual(presentation.badgeTitleKey, "telemetry.badge.experimental")
        XCTAssertEqual(presentation.primaryValueText, "2,591")
        XCTAssertEqual(presentation.detailValueText, "2,591")
        XCTAssertEqual(presentation.unitText, "raw")
        XCTAssertEqual(presentation.hexLabelKey, "telemetry.experimental.hex_label")
        XCTAssertNil(presentation.rawPayloadHexText)
        XCTAssertEqual(presentation.accessibilityValueText, "2,591 raw")
    }

    /// `showsExperimentalPIDs == true` でも通常（`.verified`）サンプルでは実験バッジと HEX を出しません。
    ///
    /// 責務: `.verified` サンプルの既定表示が維持されることを確認します。
    func testHidesExperimentalBadgeAndHexForVerifiedSample() {
        let sample = OBDPIDSample(
            request: OBDPIDRequest(service: 0x01, pid: 0x0C),
            nameKey: "obd.pid.01.0C.name",
            value: 3250.5,
            unit: "rpm",
            verificationStatus: .verified,
            rawPayload: [0x32, 0xC8],
            observedAt: LiveTelemetryPanelTestFixture.observedAt
        )
        let presentation = LiveTelemetrySampleExperimentalPresentation(
            sample: sample,
            showsExperimentalPIDs: true,
            locale: enUS
        )

        XCTAssertFalse(presentation.showsExperimentalBadge)
        XCTAssertEqual(presentation.primaryValueText, "3,250.5")
        XCTAssertEqual(presentation.detailValueText, "3,250.5")
        XCTAssertEqual(presentation.unitText, "rpm")
        XCTAssertNil(presentation.rawPayloadHexText)
        XCTAssertEqual(presentation.accessibilityValueText, "3,250.5 rpm")
    }

    /// `showsExperimentalPIDs == true` かつ `.experimental` サンプルではバッジ・暫定生値・HEX 列を出します。
    ///
    /// 責務: オレンジバッジ用キー・ロケール対応数値・`"0A 1F"` 形式 HEX 列・読み上げ文字列が揃うことを確認します。
    func testShowsExperimentalBadgeAndHexWhenEnabled() {
        let sample = makeExperimentalSample(value: 2591, unit: "raw", rawPayload: [0x0A, 0x1F])
        let presentationEN = LiveTelemetrySampleExperimentalPresentation(
            sample: sample,
            showsExperimentalPIDs: true,
            locale: enUS
        )

        XCTAssertTrue(presentationEN.showsExperimentalBadge)
        XCTAssertEqual(presentationEN.badgeTitleKey, "telemetry.badge.experimental")
        XCTAssertEqual(presentationEN.primaryValueText, "2,591")
        XCTAssertEqual(presentationEN.detailValueText, "2,591")
        XCTAssertEqual(presentationEN.unitText, "raw")
        XCTAssertEqual(presentationEN.hexLabelKey, "telemetry.experimental.hex_label")
        XCTAssertEqual(presentationEN.rawPayloadHexText, "0A 1F")
        XCTAssertEqual(presentationEN.accessibilityValueText, "2,591 raw (0A 1F)")

        let decimalSample = makeExperimentalSample(value: 12345.67, unit: "raw", rawPayload: [0x30, 0x39])
        let presentationES = LiveTelemetrySampleExperimentalPresentation(
            sample: decimalSample,
            showsExperimentalPIDs: true,
            locale: esES
        )
        XCTAssertEqual(presentationES.primaryValueText, "12.345,7")
        XCTAssertEqual(presentationES.detailValueText, "12.345,67")
        XCTAssertEqual(presentationES.rawPayloadHexText, "30 39")
        XCTAssertEqual(presentationES.accessibilityValueText, "12.345,67 raw (30 39)")
    }

    /// 実験サンプルの単位が空文字の場合は暫定単位 `"raw"` を補い、生バイト列欠落時は HEX のみ省略します。
    ///
    /// 責務: 空単位フォールバック、`rawPayload == nil`、空配列 `[]` の各境界を確認します。
    func testFallsBackToRawUnitAndHandlesMissingPayload() {
        let emptyUnitSample = makeExperimentalSample(value: 42, unit: "", rawPayload: nil)
        let presentationNilPayload = LiveTelemetrySampleExperimentalPresentation(
            sample: emptyUnitSample,
            showsExperimentalPIDs: true,
            locale: enUS
        )
        XCTAssertTrue(presentationNilPayload.showsExperimentalBadge)
        XCTAssertEqual(presentationNilPayload.unitText, "raw")
        XCTAssertNil(presentationNilPayload.rawPayloadHexText)
        XCTAssertEqual(presentationNilPayload.accessibilityValueText, "42 raw")

        let emptyPayloadSample = makeExperimentalSample(value: 42, unit: "", rawPayload: [])
        let presentationEmptyPayload = LiveTelemetrySampleExperimentalPresentation(
            sample: emptyPayloadSample,
            showsExperimentalPIDs: true,
            locale: enUS
        )
        XCTAssertNil(presentationEmptyPayload.rawPayloadHexText)
        XCTAssertEqual(presentationEmptyPayload.accessibilityValueText, "42 raw")

        let verifiedEmptyUnit = OBDPIDSample(
            request: OBDPIDRequest(service: 0x01, pid: 0x01),
            nameKey: "obd.pid.01.01.name",
            value: 10,
            unit: "",
            verificationStatus: .verified,
            observedAt: LiveTelemetryPanelTestFixture.observedAt
        )
        let verifiedPresentation = LiveTelemetrySampleExperimentalPresentation(
            sample: verifiedEmptyUnit,
            showsExperimentalPIDs: true,
            locale: enUS
        )
        XCTAssertEqual(verifiedPresentation.unitText, "")
        XCTAssertEqual(verifiedPresentation.accessibilityValueText, "10")
    }

    /// テスト用の `.experimental` サンプルを生成します。
    ///
    /// 責務: 値・単位・生バイト列を指定した未校正 PID サンプルを返します。
    private func makeExperimentalSample(
        value: Double,
        unit: String,
        rawPayload: [UInt8]?
    ) -> OBDPIDSample {
        OBDPIDSample(
            request: OBDPIDRequest(service: 0x22, pid: 0x10CB, header: 0x7A3),
            nameKey: "obd.pid.zd8.22.10CB.name",
            value: value,
            unit: unit,
            vehicleModelCode: "ZD8",
            category: .drivetrain,
            verificationStatus: .experimental,
            rawPayload: rawPayload,
            observedAt: LiveTelemetryPanelTestFixture.observedAt
        )
    }
}
