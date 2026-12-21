#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS のセッション解析の概要表示です。サンプル品質、走行サマリー、速度帯・回転域ランキング、部品・系統を一覧化します。
struct MacOSSessionLogAnalysisOverview: View {
    /// 表示するセッションです。
    let session: ConnectionSession
    /// 読込済みの時系列件数です。
    let sampleCount: Int
    /// 数値化できた件数です。
    let decodedCount: Int
    /// Raw のまま保持した件数です。
    let rawOnlyCount: Int
    /// 車速・回転数から求めた走行サマリーです。
    let summary: SessionPerformanceSummary
    /// 部品・系統別の観察結果です。
    let componentInsights: [SessionComponentInsight]
    /// Layer 1 で構築された決定論的セッション観察結果です。
    let observation: SessionTelemetryObservation?
    /// Layer 2 のオンデバイス AI サマリー生成段階です。
    let narrativePhase: SessionAnalysisNarrativePhase
    /// AI サマリー生成または再試行を要求します。
    let onRequestNarrative: () -> Void
    /// 注目イベント時刻のタップ時にルートまたは推移へジャンプします。
    let onJumpToTimestamp: (Date, OBDPIDRequest?) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// AI 性能サマリー・サンプル品質・走行サマリー・2 つのランキング・部品カードを縦に並べます。
    ///
    /// 責務: 1 件のセッションの概要を Content Card 群として構造化して描画します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            if observation != nil || narrativePhase != .idle {
                MacOSSessionLogAnalysisAISummaryCard(
                    observation: observation,
                    narrativePhase: narrativePhase,
                    onRequestNarrative: onRequestNarrative,
                    onJumpToTimestamp: onJumpToTimestamp
                )
            }
            sampleQualityStrip
            summaryCard(formatter: formatter)
            rankings
            MacOSSessionLogAnalysisComponentCard(insights: componentInsights)
        }
    }

    /// 読込済み・数式変換済み・Raw のみのサンプル品質サマリー列です。
    private var sampleQualityStrip: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160), spacing: DesignSpacingTokens.md)],
            spacing: DesignSpacingTokens.md
        ) {
            qualityTile(
                value: sampleCount,
                key: "analysis.summary.samples",
                symbol: "waveform.path.ecg",
                color: DesignColorTokens.accentCyan
            )
            qualityTile(
                value: decodedCount,
                key: "analysis.summary.decoded",
                symbol: "function",
                color: DesignColorTokens.connectedGreen
            )
            qualityTile(
                value: rawOnlyCount,
                key: "analysis.summary.raw",
                symbol: "shippingbox",
                color: DesignColorTokens.warningPeakOrange
            )
        }
    }

    /// セッション・走行サマリーカードです。
    ///
    /// 責務: 接続時間・推定走行時間・記録/推定距離と注記を 1 枚のカードにまとめます。
    /// - Parameter formatter: ロケール適用済みの文字列整形器。
    /// - Returns: サマリーカード View。
    private func summaryCard(formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.overview.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("analysis.overview.subtitle")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 180), spacing: DesignSpacingTokens.md)],
                spacing: DesignSpacingTokens.md
            ) {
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
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 速度帯と回転域のランキングを横に並べる格子です。
    private var rankings: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 300), spacing: DesignSpacingTokens.md)],
            alignment: .leading,
            spacing: DesignSpacingTokens.md
        ) {
            MacOSSessionLogAnalysisDurationRankingCard(
                title: "analysis.overview.speed_ranking",
                subtitle: "analysis.overview.speed_ranking_note",
                bands: summary.speedBands,
                unitKey: "analysis.overview.speed_band"
            )
            MacOSSessionLogAnalysisDurationRankingCard(
                title: "analysis.overview.rpm_ranking",
                subtitle: "analysis.overview.rpm_ranking_note",
                bands: summary.rpmBands,
                unitKey: "analysis.overview.rpm_band"
            )
        }
    }

    /// サンプル品質 1 項目のタイルを描画します。
    ///
    /// 責務: 件数・見出し・アイコンを等幅数字付き小型カードとして描画します。
    /// - Parameters:
    ///   - value: 表示件数。
    ///   - key: 見出しキー。
    ///   - symbol: 指標の SF Symbol。
    ///   - color: アイコン強調色。
    /// - Returns: サンプル品質タイル View。
    private func qualityTile(value: Int, key: LocalizedStringKey, symbol: String, color: Color) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: symbol)
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(value, format: .number.locale(locale))
                    .designNumericFont(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(key)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .accessibilityElement(children: .combine)
    }

    /// 走行サマリーの 1 件を値、見出し、シンボルで表示します。
    ///
    /// 責務: 1 件の表示済み走行集計を小型グループカードへ変換します。
    private func overviewMetric(value: String, key: LocalizedStringKey, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Image(systemName: symbol)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(key)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        .accessibilityElement(children: .combine)
    }
}
#endif
