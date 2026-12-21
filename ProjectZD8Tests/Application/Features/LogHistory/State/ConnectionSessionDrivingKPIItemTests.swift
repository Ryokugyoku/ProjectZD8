import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionSessionDrivingKPIItem` と `ConnectionSessionDetailTextFormatter` のKPI整形・ロケール追従・ピーク強調を検証します。
@MainActor
final class ConnectionSessionDrivingKPIItemTests: XCTestCase {
    /// `ja` / `en` / `es` ロケールで4指標の数値・単位・アイコン・ローカライズキーが仕様通り構築されることを検証します。
    ///
    /// 責務: ロケールごとの桁区切り・小数点記号・単位および表示順序を確認します。
    func testItemsFormatValuesUnitsAndLocaleSeparatorsAcrossSupportedLocales() {
        let kpi = ConnectionSessionDrivingKPI(
            maxRPM: 10_500,
            maxSpeedKilometersPerHour: 108.4,
            maxOilTemperatureCelsius: 112.6,
            maxCoolantTemperatureCelsius: -12.5,
            computedAt: Date(timeIntervalSince1970: 1_000)
        )

        let locales = ["ja_JP", "en_US", "es_ES"]
        for identifier in locales {
            let locale = Locale(identifier: identifier)
            let items = ConnectionSessionDrivingKPIItem.items(from: kpi, locale: locale)

            XCTAssertEqual(items.map(\.id), ["max-rpm", "max-speed", "max-oil", "max-coolant"], identifier)
            XCTAssertEqual(
                items.map(\.titleKey),
                [
                    "analysis.summary_stats.max_rpm",
                    "analysis.summary_stats.max_speed",
                    "analysis.summary_stats.max_oil",
                    "analysis.summary_stats.max_coolant"
                ],
                identifier
            )
            XCTAssertEqual(items.map(\.unit), ["rpm", "km/h", "°C", "°C"], identifier)
            XCTAssertEqual(
                items.map(\.systemImage),
                ["gauge.with.dots.needle.67percent", "road.lanes", "oilcan.fill", "thermometer.medium"],
                identifier
            )
            XCTAssertEqual(
                items[0].formattedValue,
                Double(10_500).formatted(.number.precision(.fractionLength(0)).locale(locale)),
                identifier
            )
            XCTAssertEqual(
                items[1].formattedValue,
                Double(108.4).formatted(.number.precision(.fractionLength(0...1)).locale(locale)),
                identifier
            )
            XCTAssertEqual(
                items[2].formattedValue,
                Double(112.6).formatted(.number.precision(.fractionLength(0...1)).locale(locale)),
                identifier
            )
            XCTAssertEqual(
                items[3].formattedValue,
                Double(-12.5).formatted(.number.precision(.fractionLength(0...1)).locale(locale)),
                identifier
            )
            XCTAssertEqual(items.map(\.isHighlightedPeak), [false, false, false, false], identifier)
        }

        let enItems = ConnectionSessionDrivingKPIItem.items(from: kpi, locale: Locale(identifier: "en_US"))
        let esItems = ConnectionSessionDrivingKPIItem.items(from: kpi, locale: Locale(identifier: "es_ES"))
        XCTAssertTrue(enItems[1].formattedValue.contains("108.4"))
        XCTAssertTrue(esItems[1].formattedValue.contains("108,4"))
    }

    /// 未取得項目（`nil`）および事後設定された非有限値が0埋めされず除外されることを検証します。
    ///
    /// 責務: 部分取得時の該当項目限定返却と全 `nil` 時の空配列返却を確認します。
    func testItemsExcludeNilAndNonFiniteMetricsWithoutZeroPadding() {
        let empty = ConnectionSessionDrivingKPI(computedAt: Date(timeIntervalSince1970: 1))
        XCTAssertEqual(ConnectionSessionDrivingKPIItem.items(from: empty, locale: Locale(identifier: "ja_JP")), [])

        var partial = ConnectionSessionDrivingKPI(
            maxRPM: 4_800,
            maxCoolantTemperatureCelsius: 88,
            computedAt: Date(timeIntervalSince1970: 2)
        )
        partial.maxSpeedKilometersPerHour = .nan
        partial.maxOilTemperatureCelsius = .infinity

        let items = ConnectionSessionDrivingKPIItem.items(from: partial, locale: Locale(identifier: "ja_JP"))
        XCTAssertEqual(items.map(\.id), ["max-rpm", "max-coolant"])
    }

    /// 高温ピーク強調判定の閾値境界（水温 `99.9` vs `100.0`、油温 `119.9` vs `120.0`）を検証します。
    ///
    /// 責務: 回転数・車速は常に非強調であり、水温・油温のみ閾値以上で `isHighlightedPeak == true` になることを確認します。
    func testItemsHighlightPeakOnlyAtOrAboveTemperatureThresholds() {
        let below = ConnectionSessionDrivingKPI(
            maxRPM: 9_000,
            maxSpeedKilometersPerHour: 240,
            maxOilTemperatureCelsius: 119.9,
            maxCoolantTemperatureCelsius: 99.9,
            computedAt: Date(timeIntervalSince1970: 1)
        )
        let belowItems = ConnectionSessionDrivingKPIItem.items(from: below, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(belowItems.map(\.isHighlightedPeak), [false, false, false, false])

        let atThreshold = ConnectionSessionDrivingKPI(
            maxRPM: 9_000,
            maxSpeedKilometersPerHour: 240,
            maxOilTemperatureCelsius: 120.0,
            maxCoolantTemperatureCelsius: 100.0,
            computedAt: Date(timeIntervalSince1970: 1)
        )
        let atItems = ConnectionSessionDrivingKPIItem.items(from: atThreshold, locale: Locale(identifier: "en_US"))
        XCTAssertEqual(atItems.map(\.isHighlightedPeak), [false, false, true, true])
    }

    /// `ConnectionSessionDetailTextFormatter` のKPI整形メソッド・非有限値フォールバック・未保持注記の3言語解決を検証します。
    ///
    /// 責務: `drivingKPIRPMText`/`SpeedText`/`TemperatureText`・`"—"` フォールバック・`ja`/`en`/`es` 注記文言を確認します。
    func testDetailTextFormatterKPIFormattingAndUnavailableNoteAcrossLocales() {
        let ja = ConnectionSessionDetailTextFormatter(locale: Locale(identifier: "ja_JP"))
        let en = ConnectionSessionDetailTextFormatter(locale: Locale(identifier: "en_US"))
        let es = ConnectionSessionDetailTextFormatter(locale: Locale(identifier: "es_ES"))

        XCTAssertEqual(ConnectionSessionDetailTextFormatter.drivingKPISectionTitleKey, "history.detail.kpi.title")
        XCTAssertEqual(
            ConnectionSessionDetailTextFormatter.drivingKPIUnavailableNoteKey,
            "history.detail.kpi.unavailable_local_raw"
        )

        XCTAssertEqual(en.drivingKPIRPMText(6_850.4), "6,850")
        XCTAssertEqual(en.drivingKPISpeedText(98.2), "98.2")
        XCTAssertEqual(es.drivingKPISpeedText(98.2), "98,2")
        XCTAssertEqual(ja.drivingKPITemperatureText(-40), "-40")
        XCTAssertEqual(ja.drivingKPITemperatureText(96.5), "96.5")

        for nonFinite in [Double.nan, .infinity, -.infinity] {
            XCTAssertEqual(ja.drivingKPIRPMText(nonFinite), "—")
            XCTAssertEqual(ja.drivingKPISpeedText(nonFinite), "—")
            XCTAssertEqual(ja.drivingKPITemperatureText(nonFinite), "—")
        }

        XCTAssertEqual(ja.drivingKPIUnavailableNoteText(), "iCloud から Raw ログを取得して解析すると計測されます")
        XCTAssertEqual(en.drivingKPIUnavailableNoteText(), "Calculated after downloading raw logs from iCloud for analysis")
        XCTAssertEqual(
            es.drivingKPIUnavailableNoteText(),
            "Se calcula al descargar los registros sin procesar de iCloud para su análisis"
        )
    }
}
