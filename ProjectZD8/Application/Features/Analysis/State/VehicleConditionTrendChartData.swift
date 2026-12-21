import Foundation
import ZD8Domain

/// 車両横断トレンドチャート用の時系列ポイント列・軸範囲・凡例を構築する純粋表示モデルです。
nonisolated struct VehicleConditionTrendChartData: Equatable, Sendable {
    /// チャート凡例や強調表示の配色ロールです（SwiftUI Color への依存を避けます）。
    nonisolated enum Tone: String, Equatable, Sendable {
        /// シアン基調の主強調です。
        case primaryAccent
        /// 閾値やピーク注意を示すオレンジ強調です。
        case attentionPeak
        /// 補助系統系列の中立表示です。
        case neutral
    }

    /// チャート上の 1 セッション時点を表すプロット点です。
    nonisolated struct Point: Equatable, Identifiable, Sendable {
        /// セッション識別子です。
        let sessionID: ConnectionSessionID
        /// セッション開始日時です。
        let startedAt: Date
        /// 中断終了セッションかを示します。
        let isInterrupted: Bool
        /// 非隠蔽総合変化スコアです（参照不足時点では `nil`）。
        let overallChangeScore: Double?
        /// 系統別の最大絶対乖離度マップです。
        let systemMaxDeviations: [TelemetryObservationSystem: Double]
        /// この時点で最も乖離が大きい系統です。
        let peakSystem: TelemetryObservationSystem?

        /// `Identifiable` が使用するセッション識別子です。
        var id: ConnectionSessionID { sessionID }
    }

    /// チャートの凡例 1 項目です。
    nonisolated struct LegendItem: Equatable, Identifiable, Sendable {
        /// 凡例項目の一意識別子です。
        let id: String
        /// 表示名のローカライズキーです。
        let labelKey: String
        /// SF Symbol 名です。
        let symbolName: String
        /// 配色ロールです。
        let tone: Tone
    }

    /// 時系列昇順に並んだプロット点一覧です。
    let points: [Point]
    /// チャート縦軸（乖離・変化スコア）の表示範囲です。
    let yAxisDomain: ClosedRange<Double>
    /// 注目閾値ガイド線の値です。
    let deviationThreshold: Double
    /// チャート凡例一覧です。
    let legendItems: [LegendItem]
    /// 比較済みスコアを持つ有効プロット点が 1 件以上あるかを示します。
    let hasComparablePoints: Bool
    /// 比較可能な点が存在しない場合に表示する透明メッセージキーです。
    let emptyMessageKey: String?

    /// 過去比較結果から横断トレンドチャート用データを構築します。
    ///
    /// 責務: 参照不足時点を 0 埋めせずに保持しつつ、軸範囲・ピーク系統・凡例を純粋に算出します。
    /// - Parameters:
    ///   - comparison: 同一車両の過去傾向比較結果。
    ///   - threshold: 乖離注意閾値（既定は `1.5`）。
    /// - Returns: チャート描画用モデル。
    static func build(
        from comparison: VehicleTelemetryTrendComparison,
        threshold: Double = 1.5
    ) -> VehicleConditionTrendChartData {
        let points = comparison.sessionPoints.map { sessionPoint in
            let peakSystem = sessionPoint.systemMaxDeviations
                .sorted { lhs, rhs in
                    if lhs.value != rhs.value {
                        return lhs.value > rhs.value
                    }
                    return lhs.key.displayOrder < rhs.key.displayOrder
                }
                .first?.key
            return Point(
                sessionID: sessionPoint.sessionID,
                startedAt: sessionPoint.startedAt,
                isInterrupted: sessionPoint.isInterrupted,
                overallChangeScore: sessionPoint.overallChangeScore,
                systemMaxDeviations: sessionPoint.systemMaxDeviations,
                peakSystem: peakSystem
            )
        }

        let yAxisDomain = resolveYAxisDomain(points: points, threshold: threshold)
        let hasComparablePoints = points.contains { $0.overallChangeScore != nil }
        let emptyMessageKey = hasComparablePoints ? nil : "analysis.condition.chart.empty_comparable"
        let legendItems = buildLegendItems()

        return VehicleConditionTrendChartData(
            points: points,
            yAxisDomain: yAxisDomain,
            deviationThreshold: threshold,
            legendItems: legendItems,
            hasComparablePoints: hasComparablePoints,
            emptyMessageKey: emptyMessageKey
        )
    }

    /// プロット点の最大値と閾値から見やすい縦軸レンジを決定します。
    ///
    /// 責務: データ 0 件や小値でも閾値線が収まり、大値時は上部に余白を確保した範囲を返します。
    private static func resolveYAxisDomain(points: [Point], threshold: Double) -> ClosedRange<Double> {
        var maxValue = 0.0
        for point in points {
            if let score = point.overallChangeScore, score.isFinite {
                maxValue = max(maxValue, score)
            }
            for deviation in point.systemMaxDeviations.values where deviation.isFinite {
                maxValue = max(maxValue, deviation)
            }
        }
        let baselineCeiling = max(2.0, (threshold * 1.35).rounded(.up))
        guard maxValue > 0 else {
            return 0.0...baselineCeiling
        }
        let padded = (maxValue * 1.15 * 2.0).rounded(.up) / 2.0
        return 0.0...max(baselineCeiling, padded)
    }

    /// チャート凡例一覧を構築します。
    ///
    /// 責務: 総合変化スコア・閾値ガイド・5 系統の固定順凡例を生成します。
    private static func buildLegendItems() -> [LegendItem] {
        var items: [LegendItem] = [
            LegendItem(
                id: "overall",
                labelKey: "analysis.condition.chart.legend.overall_score",
                symbolName: "chart.line.uptrend.xyaxis",
                tone: .primaryAccent
            ),
            LegendItem(
                id: "threshold",
                labelKey: "analysis.condition.chart.legend.deviation_threshold",
                symbolName: "exclamationmark.triangle",
                tone: .attentionPeak
            )
        ]
        let systemItems = TelemetryObservationSystem.allCases
            .sorted { $0.displayOrder < $1.displayOrder }
            .map { system in
                LegendItem(
                    id: "system.\(system.rawValue)",
                    labelKey: system.titleKey,
                    symbolName: VehicleConditionSystemSection.symbolName(for: system),
                    tone: .neutral
                )
            }
        items.append(contentsOf: systemItems)
        return items
    }
}
