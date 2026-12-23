#if os(macOS)
import SwiftUI

/// macOS エンジン解析画面の「高負荷時点火時期マージン」カードです。
struct MacOSEngineAnalysisIgnitionMarginCard: View {
    /// 点火時期マージンセクションの純粋表示データです。
    let section: EngineAnalysisPresentation.IgnitionMarginSection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 平均・最小・最大点火進角とサンプル数・`ⓘ` インスペクターを描画します。
    ///
    /// 責務: 高負荷域における点火進角の幅と最小遅角側マージンを表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
                    spacing: DesignSpacingTokens.sm
                ) {
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.ignition.avg_advance",
                        valueText: section.averageAdvanceText ?? "--"
                    )
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.ignition.min_advance",
                        valueText: section.minimumAdvanceText ?? "--"
                    )
                    DesignKeyValueMetricTile(
                        titleKey: "analysis.engine.ignition.max_advance",
                        valueText: section.maximumAdvanceText ?? "--"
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
        .accessibilityIdentifier("macos-engine-ignition-margin-card")
    }

    /// 見出しと右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.engine.ignition_margin.title"), systemImage: "bolt")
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
                    item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "engine-ignition-margin"),
                    onClose: { isInspectorPresented = false }
                )
            }
        }
    }
}
#endif
