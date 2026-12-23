#if os(macOS)
import SwiftUI

/// macOS エンジン解析画面の「暖気後アイドリング定点観察」カードです。
struct MacOSEngineAnalysisWarmIdleCard: View {
    /// 暖気後アイドルセクションの純粋表示データです。
    let section: EngineAnalysisPresentation.WarmIdleSection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 暖気後アイドリングの回転安定性・吸気負圧・燃料トリム・点火進角を描画します。
    ///
    /// 責務: 定常アイドル条件下の 6 指標を等幅数値タイルで整理し、算出根拠 `ⓘ` を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                metricsGrid
                Text(verbatim: "n = \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text(LocalizedStringKey("analysis.engine.section.no_samples"))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(DesignSpacingTokens.md)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        DesignColorTokens.backgroundGrouped,
                        in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    )
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-engine-warm-idle-card")
    }

    /// 見出しと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.engine.warm_idle.title"), systemImage: "gauge.with.needle")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Button {
                isInspectorPresented.toggle()
            } label: {
                Image(systemName: "info.circle")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(
                        width: MacOSAnalysisMetrics.inspectorButtonSize,
                        height: MacOSAnalysisMetrics.inspectorButtonSize
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
            .popover(isPresented: $isInspectorPresented, arrowEdge: .trailing) {
                DesignCalculationInspectorPopover(
                    item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "engine-warm-idle"),
                    onClose: { isInspectorPresented = false }
                )
            }
        }
    }

    /// 6 項目のアイドル定量タイル群です。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.warm_idle.avg_rpm",
                valueText: section.averageRPMText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.warm_idle.rpm_stddev",
                valueText: section.rpmStdDevText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.warm_idle.avg_map",
                valueText: section.averageMAPText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.warm_idle.avg_ltft",
                valueText: section.averageLTFTText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.warm_idle.avg_stft",
                valueText: section.averageSTFTText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.engine.warm_idle.avg_timing",
                valueText: section.averageTimingAdvanceText ?? "--"
            )
        }
    }
}
#endif
