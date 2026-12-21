import Foundation
import ZD8Domain

/// `RouteAnalysisModel` の作り直し（時刻合わせ・選択肢・地図レイヤー・グラフ生成）に用いる型と純粋処理です。
extension RouteAnalysisModel {
    /// 作り直しに渡す入力です。
    nonisolated struct RebuildInput: Sendable {
        /// 読み込んだ走行ルートです。
        let route: DrivingRoute
        /// 同じセッションの解析の時系列です。届いていなければ `nil` です。
        let samples: [SessionLogAnalysisState.TimelineSample]?
        /// 重ね合わせです。
        let overlays: [RouteAnalysisOverlay]
        /// 利用者が選んでいる色分けの元です。
        let preferredSource: RouteAnalysisColorSource?
        /// 走行環境データの取得結果です。
        let environmentResult: SessionEnvironmentWeatherResult?
        /// 色分け選択肢へ走行環境オプションを含めるかです。
        let includesEnvironmentOption: Bool
    }

    /// 作り直しの結果です。
    nonisolated struct RebuildOutput: Sendable {
        /// 時刻を揃えた時間の軸です。
        let timeline: RouteAnalysisTimeline
        /// 色分けの選択肢です。
        let options: [RouteAnalysisColorSourceOption]
        /// 実際に使った色分けの元です。
        let source: RouteAnalysisColorSource?
        /// 色分け中の指標の値の列です(指標で色分けしていない時は `nil`)。
        let values: RouteAnalysisValueSeries?
        /// 色分け中の指標の値の単位です。
        let unit: String?
        /// 地図に描く内容です。
        let layers: RouteAnalysisMapLayers
        /// 指標のグラフです。
        let metricChart: RouteAnalysisChartSeries?
        /// 標高のグラフです。
        let elevationChart: RouteAnalysisChartSeries?
        /// 色分けから生じた注記のキーです。
        let noticeKeys: [String]
        /// グラフで強調する時刻の範囲です。
        let highlightedTimeRanges: [ClosedRange<Date>]
    }

    /// 作り直しに使う純粋な部品の組です。
    typealias RebuildParts = (
        alignmentPolicy: TelemetryTimeAlignmentPolicy,
        timelineBuilder: RouteAnalysisTimelineBuilder,
        extractor: RouteAnalysisValueSeriesExtractor,
        catalog: RouteAnalysisColorSourceCatalog,
        layerBuilder: RouteAnalysisMapLayerBuilder,
        chartBuilder: RouteAnalysisChartSeriesBuilder
    )

    /// 指標で色分けしたのに、位置と時刻の合う値が1つも無い時の注記キーです。
    nonisolated private static let noMatchingValuesKey = "analysis.route.notice.no_matching_values"
    /// 時系列はあるが、色分けに使える元が無い時の注記キーです。
    nonisolated private static let noColorSourceKey = "analysis.route.notice.no_color_source"

    /// 入力から、時間の軸・値の列・選択肢・色分けの元を決め、地図とグラフを作ります。
    ///
    /// 責務: 時系列がある時だけ時刻合わせと指標ごとの値の列を作り、選んでいる元が選べなければ既定の元にします。
    /// - Parameters:
    ///   - input: 作り直しの入力。
    ///   - parts: 純粋な部品。
    /// - Returns: 作り直しの結果。
    nonisolated static func rebuilt(_ input: RebuildInput, parts: RebuildParts) -> RebuildOutput {
        var alignment = TelemetryTimeAlignment.wallClock
        var valueSeries: [RouteAnalysisColorMetric: RouteAnalysisValueSeries] = [:]
        if let samples = input.samples {
            let locations = parts.timelineBuilder.clockStamps(of: input.route)
            alignment = parts.alignmentPolicy.alignment(locations: locations, values: parts.extractor.clockStamps(in: samples))
            for metric in RouteAnalysisColorMetric.allCases {
                valueSeries[metric] = parts.extractor.series(for: metric.pid, in: samples, alignment: alignment)
            }
        }
        let timeline = parts.timelineBuilder.timeline(route: input.route, alignment: alignment)
        let options = parts.catalog.options(
            valueSeries: valueSeries,
            overlays: input.overlays,
            environmentResult: input.environmentResult,
            includesEnvironmentOption: input.includesEnvironmentOption
        )
        let isPreferredSelectable = options.contains { $0.source == input.preferredSource && $0.isEnabled }
        let source = isPreferredSelectable ? input.preferredSource : parts.catalog.defaultSource(in: options)
        return colored(timeline: timeline, valueSeries: valueSeries, options: options, source: source, input: input, parts: parts)
    }

    /// 決めた色分けの元で、地図・グラフ・注記・強調を作ります。
    ///
    /// 責務: 指標・重ね合わせ・環境レイヤーの種別に応じた地図層を構築し、必要に応じて注記キーを付与します。
    /// - Parameters:
    ///   - timeline: 時間の軸。
    ///   - valueSeries: 指標ごとの値の列。
    ///   - options: 色分けの選択肢。
    ///   - source: 使う色分けの元。
    ///   - input: 作り直しの入力。
    ///   - parts: 純粋な部品。
    /// - Returns: 作り直しの結果。
    nonisolated static func colored(
        timeline: RouteAnalysisTimeline,
        valueSeries: [RouteAnalysisColorMetric: RouteAnalysisValueSeries],
        options: [RouteAnalysisColorSourceOption],
        source: RouteAnalysisColorSource?,
        input: RebuildInput,
        parts: RebuildParts
    ) -> RebuildOutput {
        let resolved = resolveColoring(source: source, valueSeries: valueSeries, input: input)
        let layers = parts.layerBuilder.layers(timeline: timeline, coloring: resolved.coloring)
        let noticeKeys = coloringNoticeKeys(
            isMetricColoring: resolved.metricValues != nil,
            layers: layers,
            hasSamples: input.samples != nil,
            source: source
        )
        return RebuildOutput(
            timeline: timeline,
            options: options,
            source: source,
            values: resolved.metricValues?.series,
            unit: resolved.metricValues.map { $0.series.unit ?? $0.metric.fallbackUnit },
            layers: layers,
            metricChart: resolved.metricValues.flatMap { parts.chartBuilder.metricSeries($0.series, metric: $0.metric) },
            elevationChart: parts.chartBuilder.elevationSeries(timeline),
            noticeKeys: noticeKeys,
            highlightedTimeRanges: resolved.highlightedTimeRanges
        )
    }

    /// 選んだ色分けの元に対応する色分け方法・指標系列・強調範囲を解決します。
    ///
    /// 責務: `.metric`・`.overlay`・`.environment` ごとに適切な `RouteAnalysisColoring` を組み立てます。
    /// - Parameters:
    ///   - source: 使う色分けの元。
    ///   - valueSeries: 指標ごとの値の列。
    ///   - input: 作り直しの入力。
    /// - Returns: 解決された色分け方法、指標系列、強調範囲の組。
    nonisolated private static func resolveColoring(
        source: RouteAnalysisColorSource?,
        valueSeries: [RouteAnalysisColorMetric: RouteAnalysisValueSeries],
        input: RebuildInput
    ) -> (
        coloring: RouteAnalysisColoring,
        metricValues: (metric: RouteAnalysisColorMetric, series: RouteAnalysisValueSeries)?,
        highlightedTimeRanges: [ClosedRange<Date>]
    ) {
        switch source {
        case .metric(let metric):
            if let series = valueSeries[metric] {
                return (.metric(metric, series), (metric, series), [])
            }
        case .overlay(let id):
            if let overlay = input.overlays.first(where: { $0.id == id }) {
                return (.overlay(overlay), nil, overlay.highlightedTimeRanges)
            }
        case .environment:
            if case .available(let snapshot)? = input.environmentResult {
                return (.environment(snapshot), nil, [])
            }
        case nil:
            break
        }
        return (.none, nil, [])
    }

    /// 色分けから生じる注記のキーを返します。
    ///
    /// 責務: 指標で色分けしたのに値が1つも合わない時と、時系列はあるのに色分けの元が無い時の注記を、この順に並べます。
    /// - Parameters:
    ///   - isMetricColoring: 指標で色分けした時に `true`。
    ///   - layers: 作った地図の内容。
    ///   - hasSamples: 解析の時系列を受け取っている時に `true`。
    ///   - source: 使った色分けの元。
    /// - Returns: 注記のキー。
    nonisolated private static func coloringNoticeKeys(
        isMetricColoring: Bool,
        layers: RouteAnalysisMapLayers,
        hasSamples: Bool,
        source: RouteAnalysisColorSource?
    ) -> [String] {
        var noticeKeys: [String] = []
        if isMetricColoring, !layers.hasMatchedValues { noticeKeys.append(noMatchingValuesKey) }
        if hasSamples, source == nil { noticeKeys.append(noColorSourceKey) }
        return noticeKeys
    }
}
