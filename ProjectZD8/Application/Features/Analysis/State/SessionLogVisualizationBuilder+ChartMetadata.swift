import Foundation
import ZD8Domain

/// `SessionLogVisualizationBuilder` の単一セッション推移チャート用表現モード判定とセグメント分割を分離した拡張です。
nonisolated extension SessionLogVisualizationBuilder {
    /// 1系列の推移チャート描画に必要な表現モードと分割済み点列の集計結果です。
    nonisolated struct SeriesChartMetadata {
        /// チャート描画用の代表点列です。
        let points: [SessionPIDSeries.Point]
        /// 推奨される 3 表現モードです。
        let renderMode: TrendChartRenderMode
        /// 適応ギャップ切断で分割された連続セグメント列です。
        let segments: [SessionPIDSeriesSegment]
        /// 実効サンプリング周波数（Hz）です。
        let effectiveSampleRateHz: Double?
        /// 有効間隔の中央値（秒）です。
        let medianGapSeconds: TimeInterval?
        /// 描画セグメントを切断するギャップしきい値（秒）です。
        let breakGapSeconds: TimeInterval?
        /// 未計測区間（開始〜終了時刻）の配列です。
        let gapIntervals: [ClosedRange<Date>]
    }

    /// 先頭と末尾を含む等間隔の代表点へ表示用系列を縮約します。
    ///
    /// 責務: 1件の数値時系列をRaw件数を変えずグラフ描画上限内の代表点へ変換します。
    static func sampledPoints(_ points: [SessionPIDSeries.Point], maxCount: Int) -> [SessionPIDSeries.Point] {
        guard maxCount > 0, !points.isEmpty else { return [] }
        guard points.count > maxCount else { return points }
        guard maxCount > 1 else { return [points[0]] }
        let stride = Double(points.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { index in
            points[Int((Double(index) * stride).rounded())]
        }
    }

    /// 観測点列から 3 表現モード・適応ギャップ切断セグメント・未計測区間を一括算出します。
    ///
    /// 責務: 時刻順の点列を途絶区間ごとに分割し、上限点数内でチャート描画用の統計・セグメント情報を構築します。
    static func seriesChartMetadata(
        rawPoints: [SessionPIDSeries.Point],
        unit: String,
        canonicalMetricKey: String?,
        maxChartPointCount: Int
    ) -> SeriesChartMetadata {
        let ordered = rawPoints.sorted {
            $0.observedAt != $1.observedAt ? $0.observedAt < $1.observedAt : $0.id < $1.id
        }
        guard let firstPoint = ordered.first, let lastPoint = ordered.last else {
            return SeriesChartMetadata(
                points: [],
                renderMode: resolveRenderMode(
                    unit: unit,
                    canonicalMetricKey: canonicalMetricKey,
                    effectiveSampleRateHz: nil,
                    medianGapSeconds: nil
                ),
                segments: [],
                effectiveSampleRateHz: nil,
                medianGapSeconds: nil,
                breakGapSeconds: nil,
                gapIntervals: []
            )
        }
        let evaluation = AdaptiveTelemetryGapPolicy.evaluate(
            timestamps: ordered.map(\.observedAt),
            profile: .highFrequencyControl
        )
        let span = lastPoint.observedAt.timeIntervalSince(firstPoint.observedAt)
        let effectiveRate = (ordered.count >= 2 && span.isFinite && span > 0)
            ? Double(ordered.count - 1) / span
            : nil
        let renderMode = resolveRenderMode(
            unit: unit,
            canonicalMetricKey: canonicalMetricKey,
            effectiveSampleRateHz: effectiveRate,
            medianGapSeconds: evaluation.medianGapSeconds
        )
        let breakGap = AdaptiveTelemetryGapPolicy.chartBreakGapSeconds(medianGapSeconds: evaluation.medianGapSeconds)
        let (groups, gapIntervals) = splitSegmentsAndGaps(orderedPoints: ordered, breakGapSeconds: breakGap)
        let segments = downsampleSegmentGroups(groups, totalRawCount: ordered.count, maxCount: maxChartPointCount)
        return SeriesChartMetadata(
            points: segments.flatMap(\.points),
            renderMode: renderMode,
            segments: segments,
            effectiveSampleRateHz: effectiveRate,
            medianGapSeconds: evaluation.medianGapSeconds,
            breakGapSeconds: breakGap,
            gapIntervals: gapIntervals
        )
    }

    /// 単位とサンプリング実測統計からチャートの 3 表現モードを決定論的に判定します。
    ///
    /// 責務: `state` 単位は離散帯、低頻度（`< 0.15 Hz` または中央間隔 `> 6.67s`）は疎点列、その他は連続波形を返します。
    static func resolveRenderMode(
        unit: String,
        canonicalMetricKey: String?,
        effectiveSampleRateHz: Double?,
        medianGapSeconds: TimeInterval?
    ) -> TrendChartRenderMode {
        let normalizedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let catalogUnit = CanonicalMetricCatalog.descriptor(for: canonicalMetricKey)?.expectedUnit
        if normalizedUnit == CanonicalMetricUnit.state || catalogUnit == CanonicalMetricUnit.state {
            return .discreteBinaryBand
        }
        if let effectiveSampleRateHz, effectiveSampleRateHz.isFinite, effectiveSampleRateHz < 0.15 {
            return .sparseStepOrPoints
        }
        if let medianGapSeconds, medianGapSeconds.isFinite, medianGapSeconds > 6.67 {
            return .sparseStepOrPoints
        }
        return .continuousWaveformWithGapBreaks
    }

    /// 整列済み観測点列を `breakGapSeconds` 超過箇所で分割し、未計測区間を抽出します。
    ///
    /// 責務: 偽補間直線を防ぐ連続グループ配列とギャップ範囲配列を構築します。
    private static func splitSegmentsAndGaps(
        orderedPoints: [SessionPIDSeries.Point],
        breakGapSeconds: TimeInterval
    ) -> (groups: [[SessionPIDSeries.Point]], gapIntervals: [ClosedRange<Date>]) {
        guard let first = orderedPoints.first else { return ([], []) }
        var groups: [[SessionPIDSeries.Point]] = []
        var currentGroup: [SessionPIDSeries.Point] = [first]
        var gapIntervals: [ClosedRange<Date>] = []
        for point in orderedPoints.dropFirst() {
            let previous = currentGroup[currentGroup.count - 1]
            let dt = point.observedAt.timeIntervalSince(previous.observedAt)
            if dt.isFinite && dt > breakGapSeconds {
                groups.append(currentGroup)
                gapIntervals.append(previous.observedAt...point.observedAt)
                currentGroup = [point]
            } else {
                currentGroup.append(point)
            }
        }
        groups.append(currentGroup)
        return (groups, gapIntervals)
    }

    /// セグメント群の合計点数を表示上限以内へ比例間引きし、識別子付きセグメント列へ変換します。
    ///
    /// 責務: セグメント境界と端点を維持したまま合計描画点数を `maxCount` 以内に収めます。
    private static func downsampleSegmentGroups(
        _ groups: [[SessionPIDSeries.Point]],
        totalRawCount: Int,
        maxCount: Int
    ) -> [SessionPIDSeriesSegment] {
        guard totalRawCount > maxCount else {
            return groups.enumerated().map { SessionPIDSeriesSegment(id: $0.offset, points: $0.element) }
        }
        let quotas = allocateSegmentPointQuotas(groups, totalRawCount: totalRawCount, maxCount: maxCount)
        return zip(groups, quotas).enumerated().compactMap { index, pair in
            guard pair.1 > 0 else { return nil }
            let sampled = sampledPoints(pair.0, maxCount: pair.1)
            return sampled.isEmpty ? nil : SessionPIDSeriesSegment(id: index, points: sampled)
        }
    }

    /// 各連続セグメントへ比例配分する代表点数の割り当てを計算します。
    ///
    /// 責務: 全グループへ最低 1 点を優先配分しつつ総和を `maxCount` 以下に収めます。
    private static func allocateSegmentPointQuotas(
        _ groups: [[SessionPIDSeries.Point]],
        totalRawCount: Int,
        maxCount: Int
    ) -> [Int] {
        guard maxCount > 0, !groups.isEmpty else { return [] }
        if groups.count >= maxCount {
            return groups.indices.map { $0 < maxCount ? 1 : 0 }
        }
        var quotas = groups.map { group in
            let proportional = Int((Double(group.count) / Double(totalRawCount) * Double(maxCount)).rounded())
            return min(group.count, max(1, proportional))
        }
        var excess = quotas.reduce(0, +) - maxCount
        while excess > 0 {
            guard let targetIndex = quotas.indices.max(by: { quotas[$0] < quotas[$1] }),
                  quotas[targetIndex] > 1 else { break }
            quotas[targetIndex] -= 1
            excess -= 1
        }
        return quotas
    }
}
