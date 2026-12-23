#if os(macOS)
import SwiftUI

/// macOS エンジン解析画面の「上流・下流 O2 揺らぎ比」カードです。
struct MacOSEngineAnalysisOxygenCard: View {
    /// O2 揺らぎ比セクションの純粋表示データです。
    let section: EngineAnalysisPresentation.OxygenSensorSection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 上流/下流標準偏差・揺らぎ比・信号種別バッジ・`ⓘ` インスペクターを描画します。
    ///
    /// 責務: 上下流両 O2 センサーが揃っている場合のみ、触媒前後の信号揺らぎ比を提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
                spacing: DesignSpacingTokens.sm
            ) {
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.o2.fluctuation_ratio",
                    valueText: section.fluctuationRatioText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.o2.upstream_stddev",
                    valueText: section.upstreamStdDevText ?? "--"
                )
                DesignKeyValueMetricTile(
                    titleKey: "analysis.engine.o2.downstream_stddev",
                    valueText: section.downstreamStdDevText ?? "--"
                )
            }
            HStack(spacing: DesignSpacingTokens.md) {
                Text(verbatim: "n (up) = \(section.upstreamSampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(verbatim: "n (down) = \(section.downstreamSampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-engine-oxygen-card")
    }

    /// 見出し・信号種別バッジ・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.engine.o2_fluctuation.title"), systemImage: "waveform.path.ecg")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            if let signalKey = section.signalKindKey {
                DesignStatusCapsuleBadge(
                    titleKey: signalKey,
                    foregroundColor: DesignColorTokens.accentCyan,
                    backgroundColor: DesignColorTokens.accentCyan.opacity(0.14)
                )
            }

            Spacer(minLength: 0)

            if let inspector = section.inspector {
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
                        item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: "engine-oxygen-fluctuation"),
                        onClose: { isInspectorPresented = false }
                    )
                }
            }
        }
    }
}
#endif
