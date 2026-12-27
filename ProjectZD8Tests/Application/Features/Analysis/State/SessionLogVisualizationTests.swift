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

    /// 3 表現モード（離散状態帯・低頻度疎点列・連続波形）の決定論的分類を検証します。
    ///
    /// 責務: `state` 単位／`brake_switch` キー、`< 0.15 Hz` または `medianGap > 6.67s`、および標準連続波形の判定を確認します。
    func testRenderModeClassificationCoversAllThreeModes() throws {
        XCTAssertEqual(
            SessionLogVisualizationBuilder.resolveRenderMode(
                unit: " STATE ", canonicalMetricKey: nil, effectiveSampleRateHz: 1.0, medianGapSeconds: 1.0
            ),
            .discreteBinaryBand
        )
        XCTAssertEqual(
            SessionLogVisualizationBuilder.resolveRenderMode(
                unit: "", canonicalMetricKey: CanonicalMetricKey.brakeSwitch.rawValue,
                effectiveSampleRateHz: 2.0, medianGapSeconds: 0.5
            ),
            .discreteBinaryBand
        )
        XCTAssertEqual(
            SessionLogVisualizationBuilder.resolveRenderMode(
                unit: "°C", canonicalMetricKey: nil, effectiveSampleRateHz: 0.14, medianGapSeconds: 2.0
            ),
            .sparseStepOrPoints
        )
        XCTAssertEqual(
            SessionLogVisualizationBuilder.resolveRenderMode(
                unit: "°C", canonicalMetricKey: nil, effectiveSampleRateHz: 0.15, medianGapSeconds: 6.68
            ),
            .sparseStepOrPoints
        )
        let emptyMeta = SessionLogVisualizationBuilder.seriesChartMetadata(
            rawPoints: [], unit: "state", canonicalMetricKey: nil, maxChartPointCount: 600
        )
        XCTAssertEqual(emptyMeta.renderMode, .discreteBinaryBand)
        XCTAssertTrue(emptyMeta.segments.isEmpty)

        let sparseTimeline = [0.0, 10.0, 20.0, 30.0].enumerated().map { idx, t in
            makeSample(sequence: Int64(idx), time: t, service: 0x01, pid: 0x05, value: 85 + Double(idx), unit: "°C")
        }
        let sparseSeries = try XCTUnwrap(SessionLogVisualizationBuilder.series(from: sparseTimeline).first)
        XCTAssertEqual(sparseSeries.renderMode, .sparseStepOrPoints)
        XCTAssertEqual(sparseSeries.medianGapSeconds, 10.0)

        let continuousTimeline = (0..<5).map { idx in
            makeSample(sequence: Int64(idx), time: Double(idx), service: 0x01, pid: 0x0C, value: 2_000, unit: "rpm")
        }
        let continuousSeries = try XCTUnwrap(SessionLogVisualizationBuilder.series(from: continuousTimeline).first)
        XCTAssertEqual(continuousSeries.renderMode, .continuousWaveformWithGapBreaks)
        XCTAssertEqual(continuousSeries.effectiveSampleRateHz, 1.0)
    }

    /// 適応ギャップ切断による `segments` 分割、`gapIntervals` 抽出、およびセグメント跨ぎ間引きを検証します。
    ///
    /// 責務: `breakGapSeconds = max(median * 3.5, 10.0)` を超える欠測区間が偽補間せず切断されることを確認します。
    func testAdaptiveGapBreaksAndGapIntervalsSplitSegmentsAndPreserveDownsampling() throws {
        let gappedTimes = [0.0, 1.0, 2.0, 3.0, 4.0, 16.0, 17.0, 18.0, 19.0]
        let gappedTimeline = gappedTimes.enumerated().map { idx, t in
            makeSample(sequence: Int64(idx), time: t, service: 0x01, pid: 0x0C, value: Double(1_000 + idx * 100), unit: "rpm")
        }
        let gappedSeries = try XCTUnwrap(SessionLogVisualizationBuilder.series(from: gappedTimeline).first)
        XCTAssertEqual(gappedSeries.medianGapSeconds, 1.0)
        XCTAssertEqual(gappedSeries.breakGapSeconds, 10.0)
        XCTAssertEqual(gappedSeries.segments.count, 2)
        XCTAssertEqual(gappedSeries.segments.map(\.points.count), [5, 4])
        XCTAssertEqual(gappedSeries.gapIntervals, [
            Date(timeIntervalSince1970: 1_004)...Date(timeIntervalSince1970: 1_016)
        ])

        let slowTimes = [0.0, 4.0, 8.0, 12.0, 24.0, 28.0, 32.0, 47.0, 51.0]
        let slowPoints = slowTimes.enumerated().map { idx, t in
            SessionPIDSeries.Point(id: Int64(idx), observedAt: Date(timeIntervalSince1970: 1_000 + t), value: Double(idx))
        }
        let slowMeta = SessionLogVisualizationBuilder.seriesChartMetadata(
            rawPoints: slowPoints, unit: "°C", canonicalMetricKey: nil, maxChartPointCount: 600
        )
        XCTAssertEqual(slowMeta.medianGapSeconds, 4.0)
        XCTAssertEqual(slowMeta.breakGapSeconds, 14.0)
        XCTAssertEqual(slowMeta.segments.count, 2)
        XCTAssertEqual(slowMeta.gapIntervals, [Date(timeIntervalSince1970: 1_032)...Date(timeIntervalSince1970: 1_047)])

        let denseLeft = (0..<350).map { i in
            SessionPIDSeries.Point(id: Int64(i), observedAt: Date(timeIntervalSince1970: 1_000 + Double(i)), value: Double(i))
        }
        let denseRight = (0..<350).map { i in
            SessionPIDSeries.Point(id: Int64(350 + i), observedAt: Date(timeIntervalSince1970: 1_400 + Double(i)), value: Double(350 + i))
        }
        let downsampledMeta = SessionLogVisualizationBuilder.seriesChartMetadata(
            rawPoints: denseLeft + denseRight, unit: "rpm", canonicalMetricKey: nil, maxChartPointCount: 600
        )
        XCTAssertEqual(downsampledMeta.segments.count, 2)
        XCTAssertLessThanOrEqual(downsampledMeta.points.count, 600)
        XCTAssertEqual(downsampledMeta.points.first?.id, 0)
        XCTAssertEqual(downsampledMeta.points.last?.id, 699)
    }

    /// 疎側起点結合（左右対称・適応許容窓）と空配列防御を検証します。
    ///
    /// 責務: 空配列で安全に `[]` を返し、疎側系列を起点に重複なしで密側最近傍点と結合することを確認します。
    func testSparseAnchoredJoinAndEmptySeriesDefense() {
        let emptySeries = makeTestSeries(pid: 0x0D, points: [])
        let densePoints = (0..<10).map { i in
            SessionPIDSeries.Point(id: Int64(i), observedAt: Date(timeIntervalSince1970: 1_000 + Double(i) * 0.5), value: Double(i * 10))
        }
        let denseSeries = makeTestSeries(pid: 0x0D, points: densePoints)
        let sparseSeries = makeTestSeries(pid: 0x17, points: [
            .init(id: 100, observedAt: Date(timeIntervalSince1970: 1_000.4), value: 75.0),
            .init(id: 101, observedAt: Date(timeIntervalSince1970: 1_002.1), value: 82.0),
            .init(id: 102, observedAt: Date(timeIntervalSince1970: 1_020.0), value: 90.0)
        ])

        XCTAssertTrue(SessionLogVisualizationBuilder.nearestPoints(xSeries: emptySeries, ySeries: denseSeries).isEmpty)
        XCTAssertTrue(SessionLogVisualizationBuilder.nearestPoints(xSeries: denseSeries, ySeries: emptySeries).isEmpty)
        XCTAssertTrue(SessionLogVisualizationBuilder.sparseAnchoredJoinPoints(xSeries: emptySeries, ySeries: sparseSeries).isEmpty)
        XCTAssertTrue(SessionLogVisualizationBuilder.sparseAnchoredJoinPoints(xSeries: sparseSeries, ySeries: emptySeries).isEmpty)

        XCTAssertEqual(SessionLogVisualizationBuilder.sparseAnchoredJoinPoints(xSeries: denseSeries, ySeries: sparseSeries), [
            SessionPIDRelationship.Point(id: 100, x: 10.0, y: 75.0),
            SessionPIDRelationship.Point(id: 101, x: 40.0, y: 82.0)
        ])
        XCTAssertEqual(SessionLogVisualizationBuilder.sparseAnchoredJoinPoints(xSeries: sparseSeries, ySeries: denseSeries), [
            SessionPIDRelationship.Point(id: 100, x: 75.0, y: 10.0),
            SessionPIDRelationship.Point(id: 101, x: 82.0, y: 40.0)
        ])

        let widerDense = makeTestSeries(pid: 0x0D, points: [
            .init(id: 1, observedAt: Date(timeIntervalSince1970: 1_000), value: 30),
            .init(id: 2, observedAt: Date(timeIntervalSince1970: 1_001), value: 40),
            .init(id: 3, observedAt: Date(timeIntervalSince1970: 1_002), value: 50),
            .init(id: 4, observedAt: Date(timeIntervalSince1970: 1_005), value: 60)
        ])
        let edgeSparse = makeTestSeries(pid: 0x17, points: [
            .init(id: 10, observedAt: Date(timeIntervalSince1970: 1_008.2), value: 88),
            .init(id: 11, observedAt: Date(timeIntervalSince1970: 1_009.0), value: 91)
        ])
        XCTAssertEqual(
            SessionLogVisualizationBuilder.sparseAnchoredJoinPoints(xSeries: widerDense, ySeries: edgeSparse),
            [SessionPIDRelationship.Point(id: 10, x: 60, y: 88)]
        )
    }

    /// `.localCustom` の完全除外と、`originKind`（`.communityApproved` 等）の解決引き継ぎを検証します。
    ///
    /// 責務: `.localCustom` が可視化全要素から除外され、`.communityApproved` が `.officialAdmin` 同様に採用・分類・相関されることを確認します。
    func testExcludesLocalCustomAndPreservesOriginKindDuringResolution() throws {
        let localCustomReq = OBDPIDRequest(service: 0x22, pid: 0x10AA, header: 0x7E0)
        let communityATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)

        let timeline: [SessionLogAnalysisState.TimelineSample] = [
            makeSample(sequence: 1, time: 0, service: 0x01, pid: 0x0D, value: 40, unit: "km/h"),
            makeSample(sequence: 2, time: 1, service: 0x01, pid: 0x0D, value: 60, unit: "km/h"),
            SessionLogAnalysisState.TimelineSample(
                sequence: 3, observedAt: Date(timeIntervalSince1970: 1_000),
                service: localCustomReq.service, pid: localCustomReq.pid, header: localCustomReq.header,
                nameKey: nil, value: 120, unit: "°C", payload: [], decodingFailure: nil,
                appliedDefinitionRevision: 5, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: .bundled, originKind: .localCustom
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 4, observedAt: Date(timeIntervalSince1970: 1_000),
                service: legacyATF.service, pid: legacyATF.pid, nameKey: nil, value: 75, unit: "°C",
                payload: [], decodingFailure: nil, appliedDefinitionRevision: 1, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: .bundled, originKind: .officialAdmin
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 5, observedAt: Date(timeIntervalSince1970: 1_000.2),
                service: communityATF.service, pid: communityATF.pid, header: communityATF.header,
                nameKey: nil, value: 84, unit: "°C", payload: [], decodingFailure: nil,
                appliedDefinitionRevision: 2, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: .cloudkitPublic, originKind: .communityApproved
            ),
            SessionLogAnalysisState.TimelineSample(
                sequence: 6, observedAt: Date(timeIntervalSince1970: 1_001.1),
                service: communityATF.service, pid: communityATF.pid, header: communityATF.header,
                nameKey: nil, value: 86, unit: "°C", payload: [], decodingFailure: nil,
                appliedDefinitionRevision: 2, verificationStatus: .verified,
                canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
                masterSource: .cloudkitPublic, originKind: .communityApproved
            )
        ]

        let snapshot = SessionLogVisualizationBuilder.build(from: timeline)
        XCTAssertFalse(snapshot.series.contains { $0.id == localCustomReq })
        XCTAssertFalse(snapshot.series.contains { $0.id == legacyATF })
        let adoptedATF = try XCTUnwrap(snapshot.series.first { $0.id == communityATF })
        XCTAssertEqual(adoptedATF.totalPointCount, 2)
        XCTAssertEqual(adoptedATF.latestValue, 86)
        XCTAssertTrue(snapshot.componentInsights.contains { $0.series.id == communityATF && $0.component == .thermal })
        XCTAssertFalse(snapshot.componentInsights.contains { $0.series.id == localCustomReq })
        XCTAssertEqual(try XCTUnwrap(snapshot.relationships.first { $0.ySeries.id == communityATF }).points.count, 2)
    }

    private func makeTestSeries(pid: UInt16, points: [SessionPIDSeries.Point]) -> SessionPIDSeries {
        SessionPIDSeries(
            id: OBDPIDRequest(service: 0x01, pid: pid), nameKey: nil, unit: "u", vehicleModelCode: nil,
            totalPointCount: points.count, minimumValue: points.map(\.value).min() ?? 0, averageValue: 0,
            maximumValue: points.map(\.value).max() ?? 0, latestValue: points.last?.value ?? 0,
            interpretationKey: "analysis.trend.guide.generic", points: points
        )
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
