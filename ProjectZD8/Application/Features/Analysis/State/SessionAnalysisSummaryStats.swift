import Foundation
import ZD8Domain

/// 解析対象セッションの取得済み PID 系列から代表統計（最大値・平均値）を抽出する純粋型です。
///
/// 未取得の指標は 0 埋めせず除外し、ピーク強調は参考高温閾値のみに基づきます（故障断定は行いません）。
nonisolated struct SessionAnalysisSummaryStats: Equatable, Sendable {
    /// 統計サマリーに表示する 1 指標の項目です。
    struct Item: Identifiable, Equatable, Sendable {
        /// 項目を識別する安定 ID です。
        let id: String
        /// 項目の見出しを表すローカライズキーです。
        let titleKey: String
        /// 集計した代表値です。
        let value: Double
        /// 数値の単位です。
        let unit: String
        /// 高温目安などの視覚強調を行う場合に `true` です。
        let isHighlightedPeak: Bool
    }

    /// 抽出対象の PID と集計方法の定義です。
    private struct Spec {
        /// 項目の識別子です。
        let id: String
        /// 参照する OBD Service / PID です。
        let request: OBDPIDRequest
        /// 同義指標で一致させる共通指標キーです（任意）。
        let canonicalMetricKey: String?
        /// 項目の見出しを表すローカライズキーです。
        let titleKey: String
        /// PID 定義側の単位が空の場合に補う既定単位です。
        let fallbackUnit: String
        /// `true` なら平均値、`false` なら最大値を採用します。
        let usesAverage: Bool
        /// ピーク強調を行う参考高温閾値（°C）です。強調しない指標は `nil` です。
        let peakCelsiusThreshold: Double?
    }

    /// 抽出する代表指標の一覧定義です。
    private static let specs: [Spec] = [
        Spec(
            id: "max-rpm",
            request: ConnectionSessionDrivingKPIExtractor.rpmRequest,
            canonicalMetricKey: nil,
            titleKey: "analysis.summary_stats.max_rpm",
            fallbackUnit: "rpm",
            usesAverage: false,
            peakCelsiusThreshold: ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(
                for: ConnectionSessionDrivingKPIExtractor.rpmRequest
            )
        ),
        Spec(
            id: "avg-speed",
            request: ConnectionSessionDrivingKPIExtractor.speedRequest,
            canonicalMetricKey: nil,
            titleKey: "analysis.summary_stats.avg_speed",
            fallbackUnit: "km/h",
            usesAverage: true,
            peakCelsiusThreshold: ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(
                for: ConnectionSessionDrivingKPIExtractor.speedRequest
            )
        ),
        Spec(
            id: "max-speed",
            request: ConnectionSessionDrivingKPIExtractor.speedRequest,
            canonicalMetricKey: nil,
            titleKey: "analysis.summary_stats.max_speed",
            fallbackUnit: "km/h",
            usesAverage: false,
            peakCelsiusThreshold: ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(
                for: ConnectionSessionDrivingKPIExtractor.speedRequest
            )
        ),
        Spec(
            id: "max-coolant",
            request: ConnectionSessionDrivingKPIExtractor.coolantTemperatureRequest,
            canonicalMetricKey: nil,
            titleKey: "analysis.summary_stats.max_coolant",
            fallbackUnit: "°C",
            usesAverage: false,
            peakCelsiusThreshold: ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(
                for: ConnectionSessionDrivingKPIExtractor.coolantTemperatureRequest
            )
        ),
        Spec(
            id: "max-oil",
            request: ConnectionSessionDrivingKPIExtractor.oilTemperatureRequest,
            canonicalMetricKey: nil,
            titleKey: "analysis.summary_stats.max_oil",
            fallbackUnit: "°C",
            usesAverage: false,
            peakCelsiusThreshold: ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(
                for: ConnectionSessionDrivingKPIExtractor.oilTemperatureRequest
            )
        ),
        Spec(
            id: "max-atf",
            request: OBDPIDRequest(service: 0x21, pid: 0x17),
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            titleKey: "analysis.summary_stats.max_atf",
            fallbackUnit: "°C",
            usesAverage: false,
            peakCelsiusThreshold: 110
        )
    ]

    /// 表示可能な代表統計項目の一覧です。
    let items: [Item]

    /// 表示できる統計項目が 1 件も存在しない場合に `true` です。
    var isEmpty: Bool { items.isEmpty }

    /// 項目一覧を明示して統計サマリーを生成します。
    ///
    /// 責務: 指定した統計項目配列をそのまま保持します。
    /// - Parameter items: 表示対象の統計項目一覧。
    init(items: [Item] = []) {
        self.items = items
    }

    /// 数値化済み PID 系列から取得済みの代表統計のみを抽出して生成します。
    ///
    /// 責務: 存在する PID 系列の有限値のみから代表統計項目を組み立て、未取得項目は除外します。
    /// - Parameter pidSeries: 解析済みの PID 系列一覧。
    init(pidSeries: [SessionPIDSeries]) {
        let indexed = Dictionary(pidSeries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        self.items = Self.specs.compactMap { spec in
            let matchedSeries = spec.canonicalMetricKey.flatMap { metricKey in
                pidSeries.first { $0.canonicalMetricKey == metricKey }
            } ?? indexed[spec.request]
            guard let series = matchedSeries, series.totalPointCount > 0 else { return nil }
            let value = spec.usesAverage ? series.averageValue : series.maximumValue
            guard value.isFinite else { return nil }
            let unit = series.unit.isEmpty ? spec.fallbackUnit : series.unit
            return Item(
                id: spec.id,
                titleKey: spec.titleKey,
                value: value,
                unit: unit,
                isHighlightedPeak: ConnectionSessionDrivingKPIExtractor.isPeakExceeded(
                    value: value,
                    unit: unit,
                    threshold: spec.peakCelsiusThreshold
                )
            )
        }
    }
}
