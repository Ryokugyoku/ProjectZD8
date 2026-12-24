import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLogVisualizationBuilder` の観察ガイド分類・系列集計・走行サマリー・部品観察・相関構築を検証します。
@MainActor
final class SessionLogVisualizationTests: XCTestCase {
    /// 観察ガイド辞書テーブルの全 PID と未登録 PID の汎用フォールバックキーを検証します。
    ///
    /// 責務: `interpretationKey(for:)` 辞書化後の全 32 エントリと汎用フォールバックが仕様通りであることを確認します。
    func testInterpretationKeysCoverAllRegisteredPIDsAndGenericFallback() {
        let expected: [(UInt8, UInt8, String)] = [
            (0x21, 0x02, "analysis.trend.guide.zd8_distance"),
            (0x21, 0x17, "analysis.trend.guide.zd8_atf"),
            (0x01, 0x0C, "analysis.trend.guide.rpm"),
            (0x01, 0x0D, "analysis.trend.guide.speed"),
            (0x01, 0x04, "analysis.trend.guide.load"),
            (0x01, 0x05, "analysis.trend.guide.coolant"),
            (0x01, 0x06, "analysis.trend.guide.fuel_trim"),
            (0x01, 0x07, "analysis.trend.guide.fuel_trim"),
            (0x01, 0x08, "analysis.trend.guide.fuel_trim"),
            (0x01, 0x09, "analysis.trend.guide.fuel_trim"),
            (0x01, 0x10, "analysis.trend.guide.maf"),
            (0x01, 0x11, "analysis.trend.guide.throttle"),
            (0x01, 0x45, "analysis.trend.guide.throttle"),
            (0x01, 0x47, "analysis.trend.guide.throttle"),
            (0x01, 0x48, "analysis.trend.guide.throttle"),
            (0x01, 0x49, "analysis.trend.guide.throttle"),
            (0x01, 0x4A, "analysis.trend.guide.throttle"),
            (0x01, 0x4B, "analysis.trend.guide.throttle"),
            (0x01, 0x4C, "analysis.trend.guide.throttle"),
            (0x01, 0x5A, "analysis.trend.guide.throttle"),
            (0x01, 0x8D, "analysis.trend.guide.throttle"),
            (0x01, 0x1F, "analysis.trend.guide.runtime"),
            (0x01, 0x21, "analysis.trend.guide.mil_distance"),
            (0x01, 0x31, "analysis.trend.guide.codes_cleared_distance"),
            (0x01, 0xA6, "analysis.trend.guide.odometer"),
            (0x01, 0x3C, "analysis.trend.guide.exhaust_temperature"),
            (0x01, 0x3D, "analysis.trend.guide.exhaust_temperature"),
            (0x01, 0x3E, "analysis.trend.guide.exhaust_temperature"),
            (0x01, 0x3F, "analysis.trend.guide.exhaust_temperature"),
            (0x01, 0x7C, "analysis.trend.guide.exhaust_temperature"),
            (0x01, 0x42, "analysis.trend.guide.voltage"),
            (0x01, 0x5C, "analysis.trend.guide.oil_temperature"),
            (0x01, 0xFF, "analysis.trend.guide.generic")
        ]
        let timeline = expected.enumerated().map { index, entry in
            makeSample(sequence: Int64(index), time: Double(index), service: entry.0, pid: entry.1, value: 1)
        }
        let seriesByID = Dictionary(
            uniqueKeysWithValues: SessionLogVisualizationBuilder.series(from: timeline).map { ($0.id, $0) }
        )

        for (service, pid, expectedKey) in expected {
            let id = OBDPIDRequest(service: service, pid: UInt16(pid))
            XCTAssertEqual(seriesByID[id]?.interpretationKey, expectedKey, "PID \(service)-\(pid)")
        }
    }

    /// `series(from:)` の集計値・ソート順・欠損値除外・`nil` 単位補完を検証します。
    ///
    /// 責務: 数値化不能サンプル除外、統計値計算、Service/PID 昇順整列を確認します。
    func testSeriesAggregationFiltersNilValuesAndSortsByServiceAndPID() {
        let timeline = [
            makeSample(sequence: 1, time: 1, service: 0x21, pid: 0x17, value: 90, unit: nil, vehicleModelCode: "ZD8"),
            makeSample(sequence: 2, time: 2, service: 0x01, pid: 0x0D, value: nil),
            makeSample(sequence: 3, time: 3, service: 0x01, pid: 0x0D, value: 40, unit: "km/h"),
            makeSample(sequence: 4, time: 4, service: 0x01, pid: 0x0D, value: 80, unit: "km/h"),
            makeSample(sequence: 5, time: 5, service: 0x01, pid: 0x0C, value: 1_500, unit: "rpm")
        ]

        let series = SessionLogVisualizationBuilder.series(from: timeline)

        XCTAssertEqual(series.map(\.id), [
            OBDPIDRequest(service: 0x01, pid: 0x0C),
            OBDPIDRequest(service: 0x01, pid: 0x0D),
            OBDPIDRequest(service: 0x21, pid: 0x17)
        ])
        let speed = series[1]
        XCTAssertEqual(speed.totalPointCount, 2)
        XCTAssertEqual(speed.minimumValue, 40)
        XCTAssertEqual(speed.averageValue, 60)
        XCTAssertEqual(speed.maximumValue, 80)
        XCTAssertEqual(speed.latestValue, 80)
        XCTAssertEqual(series[2].unit, "")
        XCTAssertEqual(series[2].vehicleModelCode, "ZD8")
    }

    /// 600 点超の系列が先頭・末尾を保持して 600 点へ間引きされることを検証します。
    ///
    /// 責務: `totalPointCount` を維持したまま `points` が最大 600 点に縮約されることを確認します。
    func testSeriesDownsamplesBeyondMaximumPointCountPreservingEnds() {
        let timeline = (0..<1_000).map { index in
            makeSample(sequence: Int64(index), time: Double(index), service: 0x01, pid: 0x0C, value: Double(index))
        }

        let series = SessionLogVisualizationBuilder.series(from: timeline)

        XCTAssertEqual(series.count, 1)
        XCTAssertEqual(series[0].totalPointCount, 1_000)
        XCTAssertEqual(series[0].points.count, 600)
        XCTAssertEqual(series[0].points.first?.id, 0)
        XCTAssertEqual(series[0].points.last?.id, 999)
    }

    /// 走行サマリーの速度帯・回転域ランキング、欠測ギャップ除外、台形積分距離、1 km/h 未満除外を検証します。
    ///
    /// 責務: `performanceSummary` の帯集計（最大 5 件）と信頼区間フィルタが正しく動くことを確認します。
    func testPerformanceSummaryFiltersLongGapsAndComputesBandsAndDistance() {
        var timeline: [SessionLogAnalysisState.TimelineSample] = []
        let speeds: [(Double, Double)] = [
            (0, 0), (1, 36), (2, 36), (3, 72), (4, 72),
            (30, 108), (31, 108), (32, 12), (33, 25), (34, 45), (35, 55), (36, 65)
        ]
        for (index, item) in speeds.enumerated() {
            timeline.append(makeSample(sequence: Int64(index), time: item.0, service: 0x01, pid: 0x0D, value: item.1))
        }
        for index in 0..<7 {
            let value = Double(index) * 500
            timeline.append(makeSample(sequence: Int64(100 + index), time: Double(index), service: 0x01, pid: 0x0C, value: value))
        }

        let snapshot = SessionLogVisualizationBuilder.build(from: timeline)
        let summary = snapshot.performanceSummary

        XCTAssertEqual(summary.speedBands.count, 5)
        XCTAssertEqual(summary.rpmBands.count, 5)
        XCTAssertEqual(summary.estimatedMovingDuration, 9.0)
        let distance = try? XCTUnwrap(summary.estimatedDistanceKilometers)
        XCTAssertNotNil(distance)
        XCTAssertGreaterThan(distance ?? 0, 0.1)
    }

    /// 点数が 1 点以下または非有限値のみの場合は走行サマリーが空になることを検証します。
    ///
    /// 責務: 空タイムライン・単一点・`nan` 除外時の境界値を確認します。
    func testPerformanceSummaryEmptyAndSinglePointBoundaries() {
        let empty = SessionLogVisualizationBuilder.build(from: [])
        XCTAssertEqual(empty.performanceSummary, .empty)
        XCTAssertTrue(empty.series.isEmpty)
        XCTAssertTrue(empty.componentInsights.isEmpty)
        XCTAssertTrue(empty.relationships.isEmpty)

        let singleAndNaN = [
            makeSample(sequence: 1, time: 0, service: 0x01, pid: 0x0D, value: 40),
            makeSample(sequence: 2, time: 1, service: 0x01, pid: 0x0D, value: .nan)
        ]
        let snapshot = SessionLogVisualizationBuilder.build(from: singleAndNaN)
        XCTAssertEqual(snapshot.performanceSummary, .empty)
    }

    /// 部品・系統観察が 5 分類へ分類され、対象外 PID を含まないことを検証します。
    ///
    /// 責務: `.electrical` / `.thermal` / `.fuelAndIntake` / `.exhaust` / `.diagnostics` の全分類を確認します。
    func testComponentInsightsClassifySupportedComponentsAndExcludeOthers() {
        let timeline = [
            makeSample(sequence: 1, time: 1, service: 0x01, pid: 0x42, value: 14.1),
            makeSample(sequence: 2, time: 2, service: 0x01, pid: 0x05, value: 88),
            makeSample(sequence: 3, time: 3, service: 0x01, pid: 0x10, value: 12),
            makeSample(sequence: 4, time: 4, service: 0x01, pid: 0x3C, value: 420),
            makeSample(sequence: 5, time: 5, service: 0x21, pid: 0x02, value: 100),
            makeSample(sequence: 6, time: 6, service: 0x01, pid: 0x0D, value: 50)
        ]

        let snapshot = SessionLogVisualizationBuilder.build(from: timeline)
        let components = snapshot.componentInsights.map(\.component)

        XCTAssertEqual(Set(components), [.electrical, .thermal, .fuelAndIntake, .exhaust, .diagnostics])
        XCTAssertEqual(snapshot.componentInsights.count, 5)
    }

    /// 相関散布図が 3 秒以内の近接時刻を対応付け、2 点未満または 3 秒超を除外することを検証します。
    ///
    /// 責務: `relationships(from:)` の時間差閾値（3 秒）と最小点数（2 点）境界を確認します。
    func testRelationshipsMatchWithinThreeSecondsAndRequireAtLeastTwoPoints() {
        let matchedTimeline = [
            makeSample(sequence: 1, time: 0, service: 0x01, pid: 0x0C, value: 1_000),
            makeSample(sequence: 2, time: 3, service: 0x01, pid: 0x0D, value: 20),
            makeSample(sequence: 3, time: 10, service: 0x01, pid: 0x0C, value: 2_000),
            makeSample(sequence: 4, time: 11, service: 0x01, pid: 0x0D, value: 40),
            makeSample(sequence: 5, time: 20, service: 0x01, pid: 0x0C, value: 3_000),
            makeSample(sequence: 6, time: 24, service: 0x01, pid: 0x0D, value: 60)
        ]
        let snapshot = SessionLogVisualizationBuilder.build(from: matchedTimeline)

        XCTAssertEqual(snapshot.relationships.count, 1)
        XCTAssertEqual(snapshot.relationships.first?.id, "1-12-1-13")
        XCTAssertEqual(snapshot.relationships.first?.points.count, 2)

        let singleMatch = [
            makeSample(sequence: 1, time: 0, service: 0x01, pid: 0x0C, value: 1_000),
            makeSample(sequence: 2, time: 1, service: 0x01, pid: 0x0D, value: 20)
        ]
        XCTAssertTrue(SessionLogVisualizationBuilder.build(from: singleMatch).relationships.isEmpty)
    }

    /// `.experimental` サンプルの統計・グラフ・相関からの完全除外と、`0x22 0x10D2` / `odometer` の重複排除・誘導・相関を検証します。
    ///
    /// 責務: `verifiedOnlyTimeline`、`canonicalMetricKey` ガイド解決、`componentInsights` 分類、および `resolveATFSeries` 動作を確認します。
    func testExcludesExperimentalAndResolvesCanonicalATFAndOdometer() throws {
        let extATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let extOdo = OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7E0)
        let expPID = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7B0)

        let timeline: [SessionLogAnalysisState.TimelineSample] = [
            makeSample(sequence: 1, time: 0, service: 0x01, pid: 0x0D, value: 40),
            makeSample(sequence: 2, time: 1, service: 0x01, pid: 0x0D, value: 60),
            SessionLogAnalysisState.TimelineSample(
                sequence: 3, observedAt: Date(timeIntervalSince1970: 1_000),
                service: legacyATF.service, pid: legacyATF.pid, nameKey: nil, value: 70, unit: "°C",
                payload: [], decodingFailure: nil, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 4, observedAt: Date(timeIntervalSince1970: 1_000.1),
                service: extATF.service, pid: extATF.pid, header: extATF.header, nameKey: nil, value: 85, unit: "°C",
                payload: [], decodingFailure: nil, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 5, observedAt: Date(timeIntervalSince1970: 1_001.1),
                service: extATF.service, pid: extATF.pid, header: extATF.header, nameKey: nil, value: 88, unit: "°C",
                payload: [], decodingFailure: nil, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 6, observedAt: Date(timeIntervalSince1970: 1_001),
                service: extOdo.service, pid: extOdo.pid, header: extOdo.header, nameKey: nil, value: 12_345, unit: "km",
                payload: [], decodingFailure: nil, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.odometer.rawValue
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 7, observedAt: Date(timeIntervalSince1970: 1_002),
                service: expPID.service, pid: expPID.pid, header: expPID.header, nameKey: nil, value: 999, unit: "raw",
                payload: [], decodingFailure: nil, verificationStatus: .experimental
            )
        ]

        let snapshot = SessionLogVisualizationBuilder.build(from: timeline)
        XCTAssertFalse(snapshot.series.contains { $0.id == expPID })
        XCTAssertFalse(snapshot.series.contains { $0.id == legacyATF })
        let atfSeries = try XCTUnwrap(snapshot.series.first { $0.id == extATF })
        XCTAssertEqual(atfSeries.interpretationKey, "analysis.trend.guide.zd8_atf")
        let odoSeries = try XCTUnwrap(snapshot.series.first { $0.id == extOdo })
        XCTAssertEqual(odoSeries.interpretationKey, "analysis.trend.guide.odometer")

        XCTAssertTrue(snapshot.componentInsights.contains { $0.series.id == extATF && $0.component == .thermal })
        XCTAssertTrue(snapshot.componentInsights.contains { $0.series.id == extOdo && $0.component == .diagnostics })
        let atfRel = try XCTUnwrap(snapshot.relationships.first { $0.ySeries.id == extATF })
        XCTAssertEqual(atfRel.points.count, 2)

        // 手動採用元で legacyATF を指定すると legacyATF 系列に切り替わる
        let legacySnapshot = SessionLogVisualizationBuilder.build(
            from: timeline,
            metricPreferences: [CanonicalMetricKey.atFluidTemperature.rawValue: legacyATF]
        )
        XCTAssertTrue(legacySnapshot.series.contains { $0.id == legacyATF })
        XCTAssertFalse(legacySnapshot.series.contains { $0.id == extATF })
    }

    private func makeSample(
        sequence: Int64,
        time: TimeInterval,
        service: UInt8,
        pid: UInt8,
        value: Double?,
        unit: String? = "u",
        vehicleModelCode: String? = nil
    ) -> SessionLogAnalysisState.TimelineSample {
        SessionLogAnalysisState.TimelineSample(
            sequence: sequence,
            observedAt: Date(timeIntervalSince1970: 1_000 + time),
            service: service,
            pid: UInt16(pid),
            nameKey: nil,
            value: value,
            unit: unit,
            vehicleModelCode: vehicleModelCode,
            payload: [],
            decodingFailure: nil
        )
    }
}
