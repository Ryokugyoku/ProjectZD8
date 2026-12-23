#if os(macOS)
import SwiftUI

/// macOS エンジン解析画面の「減速時吸気負圧観察」カードです。
struct MacOSEngineAnalysisDecelVacuumCard: View {
    /// 減速負圧セクションの純粋表示データです。
    let section: EngineAnalysisPresentation.DecelerationVacuumSection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 減速時最小 MAP・平均 MAP・サンプル数と `ⓘ` インスペクターを描画します。
    ///
    /// 責務: スロットル全閉減速時の吸気負圧分布を客観数値として表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
                    spacing: DesignSpacingTokens.sm
                ) {
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.decel.min_map",
                        valueText: section.minimumMAPText ?? "--"
                    )
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.decel.avg_map",
                        valueText: section.averageMAPText ?? "--"
                    )
                }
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
        .accessibilityIdentifier("macos-engine-decel-vacuum-card")
    }

    /// 見出しと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.engine.deceleration_vacuum.title"), systemImage: "arrow.down.right.circle")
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
                    item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "engine-decel-vacuum"),
                    onClose: { isInspectorPresented = false }
                )
            }
        }
    }
}
#endif
