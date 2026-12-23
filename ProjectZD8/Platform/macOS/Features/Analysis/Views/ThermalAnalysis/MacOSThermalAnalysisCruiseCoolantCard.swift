#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 熱マネジメント解析画面の「巡航時水温安定帯」観察カードです。
struct MacOSThermalAnalysisCruiseCoolantCard: View {
    /// 巡航水温安定帯セクションの純粋表示データです。
    let section: ThermalAnalysisPresentation.CruiseCoolantSection
    /// `ⓘ` 算出根拠ポップオーバー表示状態です。
    @State private var isInspectorPresented = false

    /// 安定傾向バッジ・詳細説明・巡航水温統計タイル・`ⓘ` インスペクターを描画します。
    ///
    /// 責務: 定常巡航区間の冷却水温推移とばらつきを客観表現で提示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            if section.hasData {
                Text(LocalizedStringKey(section.tendencyDetailKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                metricsGrid
                Text(verbatim: "n = \(section.sampleCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text(LocalizedStringKey(section.tendencyDetailKey))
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
        .accessibilityIdentifier("macos-thermal-cruise-coolant-card")
    }

    /// タイトル・傾向バッジ・右上 `ⓘ` ボタン行です。
    private var headerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.thermal.cruise_coolant.title"), systemImage: "thermometer.medium")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            DesignStatusCapsuleBadge(
                titleKey: section.tendencyBadgeKey,
                foregroundColor: tendencyColor,
                backgroundColor: tendencyColor.opacity(0.14)
            )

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
                    item: MacOSAnalysisInspectorAdapter.makeItem(from: section.inspector, id: "thermal-cruise-coolant"),
                    onClose: { isInspectorPresented = false }
                )
            }
        }
    }

    /// 巡航水温の平均・標準偏差・最小・最大タイル群です。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cruise.avg_temp",
                valueText: section.averageCoolantText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cruise.stddev",
                valueText: section.standardDeviationText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cruise.min_temp",
                valueText: section.minimumCoolantText ?? "--"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.cruise.max_temp",
                valueText: section.maximumCoolantText ?? "--"
            )
        }
    }

    /// 巡航水温傾向に対応する色です。
    private var tendencyColor: Color {
        switch section.tendency {
        case .insufficientData: DesignColorTokens.textTertiary
        case .stableBand: DesignColorTokens.connectedGreen
        case .overcoolingTendency, .elevatedTemperatureTendency, .wideFluctuation:
            DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
