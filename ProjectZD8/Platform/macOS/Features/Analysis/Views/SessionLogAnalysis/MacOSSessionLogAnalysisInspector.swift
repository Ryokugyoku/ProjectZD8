#if os(macOS)
import SwiftUI

/// macOS のセッション解析画面右側に配置する固定幅（300pt）の Inspector ペインです。
///
/// 交通規制照合サマリー・フィルター・一覧、取得済み PID の最大値・平均値統計、および出典・注意書きを縦に配置します。
struct MacOSSessionLogAnalysisInspector: View {
    /// PID 時系列解析の状態です。
    let analysisState: SessionLogAnalysisState
    /// 交通規制の照合の表示状態です。
    let roadRegulationReviewState: SessionRoadRegulationReviewState
    /// 交通規制の照合の型付き操作を送出します。
    let sendRoadRegulationReview: (SessionRoadRegulationReviewAction) -> Void
    /// 交通規制の一覧行を選んだときの操作を送出します。
    let onSelectRoadRegulationRow: (SessionRoadRegulationReviewRow) -> Void
    /// 適用定義インスペクターポップオーバーの表示状態です。
    @State private var isDefinitionPopoverPresented = false

    /// 右 Inspector ペインを描画します。
    ///
    /// 責務: 交通規制照合セクション・代表統計カード・適用PID定義/リビジョン・注意書き/出典を縦に並べます。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                MacOSSessionLogAnalysisRoadRegulationSection(
                    state: roadRegulationReviewState,
                    send: sendRoadRegulationReview,
                    onSelectRow: onSelectRoadRegulationRow
                )

                let summaryStats = SessionAnalysisSummaryStats(pidSeries: analysisState.pidSeries)
                if !summaryStats.isEmpty {
                    dividerLine
                    MacOSSessionLogAnalysisSummaryStatsCard(stats: summaryStats)
                }

                if let appliedInspector = analysisState.appliedInspectorPresentation {
                    dividerLine
                    appliedDefinitionSummaryCard(appliedInspector)
                }

                dividerLine
                MacOSSessionLogAnalysisRoadRegulationAttribution(
                    attribution: roadRegulationReviewState.attribution,
                    showsDetails: roadRegulationReviewState.status == .loaded
                )
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(width: MacOSRouteAnalysisMetrics.inspectorWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DesignColorTokens.backgroundElevated)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-inspector")
    }

    /// 適用 PID 定義リビジョン・採用 PID 一覧および `ⓘ` ポップオーバー導線カードです。
    ///
    /// 責務: 右 Inspector 内で実採用 PID のリビジョンと採用ソースを一目で確認し、詳細ポップオーバーも開けるようにします。
    private func appliedDefinitionSummaryCard(
        _ inspector: AnalysisCalculationInspectorPresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(inspector.titleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Button {
                    isDefinitionPopoverPresented.toggle()
                } label: {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
                .accessibilityIdentifier("macos-session-analysis-definition-inspector")
                .popover(isPresented: $isDefinitionPopoverPresented, arrowEdge: .leading) {
                    DesignCalculationInspectorPopover(
                        item: MacOSAnalysisInspectorAdapter.makeItem(
                            from: inspector,
                            id: "session-applied-definitions"
                        ),
                        onClose: { isDefinitionPopoverPresented = false }
                    )
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(inspector.pidItems.enumerated()), id: \.element.id) { index, pid in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignColorTokens.separatorSubtle)
                            .frame(height: 1)
                    }
                    HStack(spacing: DesignSpacingTokens.xs) {
                        Text(verbatim: pid.hexCode)
                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(DesignColorTokens.accentCyan)
                        Text(LocalizedStringKey(pid.labelKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if let revisionText = pid.revisionText {
                            Text(verbatim: revisionText)
                                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                                .foregroundStyle(DesignColorTokens.accentCyan)
                                .padding(.horizontal, DesignSpacingTokens.xs)
                                .padding(.vertical, 1)
                                .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
                        }
                    }
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, DesignSpacingTokens.xs)
                }
            }
            .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        }
    }

    /// セクション間の 1pt ヘアライン区切り線です。
    private var dividerLine: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
