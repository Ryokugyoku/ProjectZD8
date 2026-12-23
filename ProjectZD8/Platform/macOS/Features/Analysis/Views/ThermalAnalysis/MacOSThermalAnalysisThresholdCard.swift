#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 熱マネジメント解析画面の「オイル耐熱プリセット解決・しきい値設定」サマリーカードです。
struct MacOSThermalAnalysisThresholdCard: View {
    /// 現在のオイル耐熱しきい値解決情報です。
    let configuration: ThermalAnalysisPresentation.OilThresholdConfiguration
    /// 設定編集シートを開くコールバックです。
    let onEditThresholds: () -> Void

    /// しきい値解決元・プリセット名・粘度/規格・3 境界温度・編集ボタンを描画します。
    ///
    /// 責務: 自動解決元または手動上書き状態を明示し、ローカルドラフト編集シートへの導線を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            matchedMetadataRow
            thresholdsGrid
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-thermal-threshold-card")
    }

    /// 解決元バッジ・プリセット名・編集ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey("analysis.thermal.threshold.title"), systemImage: "slider.horizontal.3")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)

            DesignStatusCapsuleBadge(
                titleKey: configuration.sourceBadgeKey,
                foregroundColor: sourceColor,
                backgroundColor: sourceColor.opacity(0.14)
            )

            Spacer(minLength: 0)

            Button(action: onEditThresholds) {
                Label(LocalizedStringKey("analysis.thermal.threshold.action.edit"), systemImage: "pencil")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(DesignColorTokens.accentCyan)
            .disabled(configuration.isSavingPreferences)
            .accessibilityIdentifier("macos-thermal-edit-thresholds-button")
        }
    }

    /// プリセット名および整備記録由来の粘度・規格表示行です。
    private var matchedMetadataRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(configuration.presetNameKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)

            if let viscosity = configuration.matchedViscosity, !viscosity.isEmpty {
                Text(verbatim: viscosity)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.vertical, 2)
                    .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
            }
            if let standard = configuration.matchedStandard, !standard.isEmpty {
                Text(verbatim: standard)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    /// 未暖気・注意帯・高負荷帯の 3 しきい値タイルです。
    private var thresholdsGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: MacOSAnalysisMetrics.metricTileMinWidth), spacing: DesignSpacingTokens.sm)],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.threshold.cold_run",
                valueText: configuration.coldRunThresholdText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.threshold.warning",
                valueText: configuration.warningThresholdText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.thermal.threshold.severe",
                valueText: configuration.severeThresholdText
            )
        }
    }

    /// 解決元に応じた強調色です。
    private var sourceColor: Color {
        switch configuration.source {
        case .userOverride: DesignColorTokens.warningPeakOrange
        case .maintenanceRecord: DesignColorTokens.connectedGreen
        case .defaultStandard: DesignColorTokens.accentCyan
        }
    }
}
#endif
