#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション解析の概要表示です。AI 性能サマリー・セッション時間・距離・速度帯・回転域・部品・系統を整理して表示します。
struct IOSSessionLogAnalysisOverview: View {
    /// 表示するセッションです。
    let session: ConnectionSession
    /// 車速・回転数から求めた走行サマリーです。
    let summary: SessionPerformanceSummary
    /// 部品・系統別の観察結果です。
    let componentInsights: [SessionComponentInsight]
    /// 単一セッションに対する決定論的な 5 系統観察結果です。
    let observation: SessionTelemetryObservation?
    /// オンデバイス AI サマリーの生成段階です。
    let narrativePhase: SessionAnalysisNarrativePhase
    /// AI サマリー生成または再試行を要求するアクションです。
    let onRequestNarrative: () -> Void
    /// 注目イベント時刻と根拠 PID へのジャンプを通知するアクションです。
    let onJumpToTimestamp: (Date, OBDPIDRequest?) -> Void
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// AI サマリーカード・走行サマリー・2 つのランキング・部品・系統カードを縦に並べます。
    ///
    /// 責務: 最上部に全体観察と時刻ジャンプを備えた AI 性能サマリーを配置し、下段の数値集計・部品詳細と役割を分担させます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            if observation != nil || narrativePhase != .idle {
                IOSSessionLogAnalysisAISummaryCard(
                    observation: observation,
                    narrativePhase: narrativePhase,
                    onRequestNarrative: onRequestNarrative,
                    onJumpToTimestamp: onJumpToTimestamp
                )
            }
            summaryCard
            IOSSessionLogAnalysisDurationRankingCard(
                title: "analysis.overview.speed_ranking",
                subtitle: "analysis.overview.speed_ranking_note",
                bands: summary.speedBands,
                unitKey: "analysis.overview.speed_band"
            )
            IOSSessionLogAnalysisDurationRankingCard(
                title: "analysis.overview.rpm_ranking",
                subtitle: "analysis.overview.rpm_ranking_note",
                bands: summary.rpmBands,
                unitKey: "analysis.overview.rpm_band"
            )
            IOSSessionLogAnalysisComponentCard(insights: componentInsights)
        }
    }

    /// 接続時間・推定走行時間・距離のカードです。
    private var summaryCard: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("analysis.overview.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("analysis.overview.subtitle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: DesignSpacingTokens.sm) {
                overviewMetric(
                    value: formatter.sessionDurationText(session),
                    key: "analysis.overview.session_duration",
                    symbol: "clock"
                )
                overviewMetric(
                    value: formatter.movingDurationText(summary),
                    key: "analysis.overview.moving_duration",
                    symbol: "car.side"
                )
                overviewMetric(
                    value: formatter.distanceText(session: session, summary: summary),
                    key: LocalizedStringKey(formatter.distanceTitleKey(session)),
                    symbol: "road.lanes"
                )
            }
            Text("analysis.overview.estimate_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 走行サマリーの 1 件を値、見出し、シンボルで表示します。
    ///
    /// 責務: 1 件の表示済み走行集計を iPhone 向け小型タイルへ変換します。
    /// - Parameters:
    ///   - value: 表示用に整形済みの値。
    ///   - key: 値の意味を示すローカライズキー。
    ///   - symbol: 集計概念を示す SF Symbol。
    /// - Returns: 走行サマリー内の小型タイル。
    private func overviewMetric(value: String, key: LocalizedStringKey, symbol: String) -> some View {
        let tileShape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Image(systemName: symbol)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(key)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundSecondary, in: tileShape)
        .overlay {
            tileShape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }
}
#endif
