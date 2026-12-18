import Foundation
import XCTest
@testable import ProjectZD8

/// `RouteAnalysisLinkedChartLayout` の共通 X 軸時間ドメイン算出と描画準備状態の境界値を検証します。
@MainActor
final class RouteAnalysisLinkedChartLayoutTests: XCTestCase {
    /// 両系列が `nil` または空点列のとき、ドメインが `nil` かつ全描画フラグが `false` になることを検証します。
    ///
    /// 責務: 空データ境界で `xDomain` が生成されず、`hasAnyChart` が偽になることを確認します。
    func testNilAndEmptySeriesProduceNilDomainAndFalseFlags() {
        let nilLayout = RouteAnalysisLinkedChartLayout(metricChart: nil, elevationChart: nil)
        XCTAssertNil(nilLayout.xDomain)
        XCTAssertFalse(nilLayout.hasMetricChart)
        XCTAssertFalse(nilLayout.hasElevationChart)
        XCTAssertFalse(nilLayout.hasAnyChart)

        let emptyMetric = makeSeries(dates: [])
        let emptyElevation = makeSeries(dates: [])
        let emptyLayout = RouteAnalysisLinkedChartLayout(metricChart: emptyMetric, elevationChart: emptyElevation)
        XCTAssertNil(emptyLayout.xDomain)
        XCTAssertFalse(emptyLayout.hasMetricChart)
        XCTAssertFalse(emptyLayout.hasElevationChart)
        XCTAssertFalse(emptyLayout.hasAnyChart)
    }

    /// 単一点または同時刻点のみの場合に前後等間隔の余白が付与されることを検証します。
    ///
    /// 責務: `minimumSpan` 既定値（2 秒 → ±1 秒）と最小クランプ（1 秒未満指定時 ±0.5 秒）を確認します。
    func testSinglePointAndSameTimestampApplyHalfSpanPadding() {
        let center = date(100)
        let singleMetric = makeSeries(dates: [center])
        let defaultSpanLayout = RouteAnalysisLinkedChartLayout(metricChart: singleMetric, elevationChart: nil)

        XCTAssertEqual(defaultSpanLayout.xDomain, date(99)...date(101))
        XCTAssertTrue(defaultSpanLayout.hasMetricChart)
        XCTAssertFalse(defaultSpanLayout.hasElevationChart)
        XCTAssertTrue(defaultSpanLayout.hasAnyChart)

        let sameTimeElevation = makeSeries(dates: [center])
        let clampedSpanLayout = RouteAnalysisLinkedChartLayout(
            metricChart: singleMetric,
            elevationChart: sameTimeElevation,
            minimumSpan: 0
        )

        XCTAssertEqual(clampedSpanLayout.xDomain, date(99.5)...date(100.5))
        XCTAssertTrue(clampedSpanLayout.hasMetricChart)
        XCTAssertTrue(clampedSpanLayout.hasElevationChart)
        XCTAssertTrue(clampedSpanLayout.hasAnyChart)
    }

    /// 片側のみの複数点系列と、両側で時間帯がずれた複数点系列の共通 X 軸統合を検証します。
    ///
    /// 責務: 片側欠損時のドメイン算出および両系列の最小〜最大時刻統合を確認します。
    func testCombinesTimeRangesAcrossMetricAndElevationSeries() {
        let elevationOnly = RouteAnalysisLinkedChartLayout(
            metricChart: nil,
            elevationChart: makeSeries(dates: [date(10), date(30)])
        )
        XCTAssertEqual(elevationOnly.xDomain, date(10)...date(30))
        XCTAssertFalse(elevationOnly.hasMetricChart)
        XCTAssertTrue(elevationOnly.hasElevationChart)
        XCTAssertTrue(elevationOnly.hasAnyChart)

        let combined = RouteAnalysisLinkedChartLayout(
            metricChart: makeSeries(dates: [date(15), date(60)]),
            elevationChart: makeSeries(dates: [date(5), date(45)])
        )
        XCTAssertEqual(combined.xDomain, date(5)...date(60))
        XCTAssertTrue(combined.hasMetricChart)
        XCTAssertTrue(combined.hasElevationChart)
        XCTAssertTrue(combined.hasAnyChart)
    }

    private func makeSeries(dates: [Date]) -> RouteAnalysisChartSeries {
        let points = dates.enumerated().map { index, date in
            RouteAnalysisChartPoint(id: index, date: date, value: Double(index), lineID: 0)
        }
        return RouteAnalysisChartSeries(
            titleKey: "test.title",
            unit: "u",
            points: points,
            minimum: 0,
            maximum: Double(max(0, dates.count - 1))
        )
    }

    private func date(_ offset: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_000 + offset)
    }
}
