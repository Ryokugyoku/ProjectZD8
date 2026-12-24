import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionAnalysisSummaryStats` の統計抽出・未取得除外・単位補完・高温ピーク強調境界を検証します。
@MainActor
final class SessionAnalysisSummaryStatsTests: XCTestCase {
    /// 空配列および `totalPointCount == 0` の系列では統計項目が生成されないことを検証します。
    ///
    /// 責務: 未取得指標を 0 埋めせず除外する仕様を確認します。
    func testEmptyAndZeroPointCountSeriesProduceEmptyStats() {
        let emptyStats = SessionAnalysisSummaryStats(pidSeries: [])
        XCTAssertTrue(emptyStats.isEmpty)
        XCTAssertEqual(emptyStats.items, [])

        let zeroPointRPM = makeSeries(service: 0x01, pid: 0x0C, totalPointCount: 0, average: 1_000, maximum: 5_000, unit: "rpm")
        let zeroStats = SessionAnalysisSummaryStats(pidSeries: [zeroPointRPM])
        XCTAssertTrue(zeroStats.isEmpty)

        let explicit = SessionAnalysisSummaryStats(items: [
            .init(id: "custom", titleKey: "k", value: 42, unit: "u", isHighlightedPeak: false)
        ])
        XCTAssertFalse(explicit.isEmpty)
        XCTAssertEqual(explicit.items.count, 1)
    }

    /// 6 つの代表指標の順序・平均/最大使い分け・`titleKey`・単位引き継ぎを検証します。
    ///
    /// 責務: 全代表 PID が存在する場合に仕様通りの値とローカライズキーが抽出されることを確認します。
    func testExtractsAllSixRepresentativeMetricsWithAverageAndMaximum() {
        let series = [
            makeSeries(service: 0x01, pid: 0x0C, average: 2_500, maximum: 6_850, unit: "rpm"),
            makeSeries(service: 0x01, pid: 0x0D, average: 49.4, maximum: 98.2, unit: "km/h"),
            makeSeries(service: 0x01, pid: 0x05, average: 85, maximum: 95, unit: "°C"),
            makeSeries(service: 0x01, pid: 0x5C, average: 95, maximum: 112, unit: "℃"),
            makeSeries(service: 0x21, pid: 0x17, average: 80, maximum: 105, unit: "°C")
        ]

        let stats = SessionAnalysisSummaryStats(pidSeries: series)

        XCTAssertEqual(stats.items, [
            .init(id: "max-rpm", titleKey: "analysis.summary_stats.max_rpm", value: 6_850, unit: "rpm", isHighlightedPeak: false),
            .init(id: "avg-speed", titleKey: "analysis.summary_stats.avg_speed", value: 49.4, unit: "km/h", isHighlightedPeak: false),
            .init(id: "max-speed", titleKey: "analysis.summary_stats.max_speed", value: 98.2, unit: "km/h", isHighlightedPeak: false),
            .init(id: "max-coolant", titleKey: "analysis.summary_stats.max_coolant", value: 95, unit: "°C", isHighlightedPeak: false),
            .init(id: "max-oil", titleKey: "analysis.summary_stats.max_oil", value: 112, unit: "℃", isHighlightedPeak: false),
            .init(id: "max-atf", titleKey: "analysis.summary_stats.max_atf", value: 105, unit: "°C", isHighlightedPeak: false)
        ])
    }

    /// 一部 PID のみ存在する場合、存在しない項目と非有限値項目が除外され、空単位が補完されることを検証します。
    ///
    /// 責務: 部分取得・`nan`/`infinity` 除外・`fallbackUnit` 補完・重複 PID 先頭優先を確認します。
    func testPartialSeriesFiltersNonFiniteValuesAndAppliesFallbackUnit() {
        let series = [
            makeSeries(service: 0x01, pid: 0x0C, average: 1_500, maximum: 3_200, unit: ""),
            makeSeries(service: 0x01, pid: 0x0C, average: 9_999, maximum: 9_999, unit: "rpm"),
            makeSeries(service: 0x01, pid: 0x0D, average: .nan, maximum: 80, unit: ""),
            makeSeries(service: 0x01, pid: 0x05, average: 80, maximum: .infinity, unit: "°C")
        ]

        let stats = SessionAnalysisSummaryStats(pidSeries: series)

        XCTAssertEqual(stats.items, [
            .init(id: "max-rpm", titleKey: "analysis.summary_stats.max_rpm", value: 3_200, unit: "rpm", isHighlightedPeak: false),
            .init(id: "max-speed", titleKey: "analysis.summary_stats.max_speed", value: 80, unit: "km/h", isHighlightedPeak: false)
        ])
    }

    /// 水温・油温・ATF 温度の参考ピーク閾値境界と摂氏以外の単位での非強調を検証します。
    ///
    /// 責務: 水温 `100°C`・油温 `120°C`・ATF `110°C` の閾値以上でのみ `isHighlightedPeak` が真になることを確認します。
    func testPeakTemperatureHighlightThresholdsAndCelsiusUnitGuard() {
        let belowThreshold = SessionAnalysisSummaryStats(pidSeries: [
            makeSeries(service: 0x01, pid: 0x05, average: 80, maximum: 99.9, unit: "°C"),
            makeSeries(service: 0x01, pid: 0x5C, average: 90, maximum: 119.9, unit: "°C"),
            makeSeries(service: 0x21, pid: 0x17, average: 85, maximum: 109.9, unit: "℃")
        ])
        XCTAssertTrue(belowThreshold.items.allSatisfy { !$0.isHighlightedPeak })

        let atThreshold = SessionAnalysisSummaryStats(pidSeries: [
            makeSeries(service: 0x01, pid: 0x05, average: 80, maximum: 100.0, unit: "°C"),
            makeSeries(service: 0x01, pid: 0x5C, average: 90, maximum: 120.0, unit: "℃"),
            makeSeries(service: 0x21, pid: 0x17, average: 85, maximum: 110.0, unit: "°C")
        ])
        XCTAssertEqual(atThreshold.items.map(\.isHighlightedPeak), [true, true, true])

        let fahrenheit = SessionAnalysisSummaryStats(pidSeries: [
            makeSeries(service: 0x01, pid: 0x05, average: 180, maximum: 220, unit: "°F")
        ])
        XCTAssertEqual(fahrenheit.items.map(\.isHighlightedPeak), [false])
    }

    /// 16bit 拡張 `at_fluid_temperature`（`0x22 0x10D2`）系列が `max-atf` へ統合集計されることを検証します。
    ///
    /// 責務: `canonicalMetricKey` 一致による `max-atf` 抽出と高温閾値（`110°C`）強調を確認します。
    func testCanonicalATFluidTemperatureExtendedSeriesIntegratesIntoMaxATF() {
        let extendedATF = SessionPIDSeries(
            id: OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3),
            nameKey: "obd.pid.zd8.atf",
            unit: "°C",
            vehicleModelCode: "ZD8",
            totalPointCount: 3,
            minimumValue: 85,
            averageValue: 95,
            maximumValue: 112.5,
            latestValue: 112.5,
            interpretationKey: "analysis.trend.guide.zd8_atf",
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            points: []
        )

        let stats = SessionAnalysisSummaryStats(pidSeries: [extendedATF])

        XCTAssertEqual(stats.items, [
            .init(
                id: "max-atf",
                titleKey: "analysis.summary_stats.max_atf",
                value: 112.5,
                unit: "°C",
                isHighlightedPeak: true
            )
        ])
    }

    private func makeSeries(
        service: UInt8,
        pid: UInt8,
        totalPointCount: Int = 5,
        average: Double,
        maximum: Double,
        unit: String
    ) -> SessionPIDSeries {
        SessionPIDSeries(
            id: OBDPIDRequest(service: service, pid: UInt16(pid)),
            nameKey: nil,
            unit: unit,
            vehicleModelCode: nil,
            totalPointCount: totalPointCount,
            minimumValue: 0,
            averageValue: average,
            maximumValue: maximum,
            latestValue: maximum,
            interpretationKey: "analysis.trend.guide.generic",
            points: []
        )
    }
}
