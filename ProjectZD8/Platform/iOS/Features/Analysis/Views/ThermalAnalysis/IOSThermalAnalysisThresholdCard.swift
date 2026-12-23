#if os(iOS)
import SwiftUI

/// 熱マネジメント詳細画面のオイル耐熱しきい値ソース表示・編集導線カードです。
struct IOSThermalAnalysisThresholdCard: View {
    /// オイル耐熱しきい値の解決状態と保存状態です。
    let configuration: ThermalAnalysisPresentation.OilThresholdConfiguration
    /// 解析対象セッション数です。
    let analyzedSessionCount: Int
    /// ワークスペース操作の送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void
    /// 編集シートを開くコールバックです。
    let onEdit: () -> Void

    /// しきい値ソース・プリセット・3 境界温度・編集ボタン・エラーバナーを描画します。
    ///
    /// 責務: 適用中しきい値の根拠（整備記録自動解決／手動上書き／標準既定）を透明表示し、編集シートを開きます。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSAnalysisMetrics.cardSpacing) {
            headerRow
            thresholdTiles
            matchedRecordRow
            if let failureKey = configuration.preferencesFailureKey {
                failureBanner(key: failureKey)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-thermal-threshold-card")
    }

    /// プリセット名・解決ソースバッジ・編集ボタンの上段行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(configuration.presetNameKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    if configuration.isSavingPreferences {
                        ProgressView()
                            .controlSize(.small)
                            .tint(DesignColorTokens.accentCyan)
                    }
                }
                DesignStatusCapsuleBadge(
                    titleKey: configuration.sourceBadgeKey,
                    foregroundColor: sourceColor,
                    backgroundColor: sourceColor.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity)
                )
            }
            Spacer(minLength: 0)
            Button(action: onEdit) {
                Label("analysis.thermal.threshold.edit_button", systemImage: "slider.horizontal.3")
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .frame(minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                    .contentShape(Rectangle())
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-thermal-edit-thresholds-button")
        }
    }

    /// 未暖気・注意帯・高負荷帯の 3 温度タイルです。
    private var thresholdTiles: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing),
                GridItem(.flexible(), spacing: IOSAnalysisMetrics.gridSpacing)
            ],
            spacing: IOSAnalysisMetrics.gridSpacing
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

    /// 整備記録由来メタデータ（粘度・規格）と対象セッション件数行です。
    private var matchedRecordRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let viscosity = configuration.matchedViscosity, !viscosity.isEmpty {
                Text(verbatim: viscosity)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            if let standard = configuration.matchedStandard, !standard.isEmpty {
                Text(verbatim: standard)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            Text(verbatim: "\(analyzedSessionCount)")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
    }

    /// 設定保存失敗時のローカルエラー行です。
    ///
    /// 責務: 保存失敗通知とエラー消去導線を提供します。
    private func failureBanner(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                send(.preferencesErrorDismissed)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("common.close"))
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.warningPeakOrange.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity),
            in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
        )
    }

    /// しきい値解決元に応じたアクセント色です。
    private var sourceColor: Color {
        switch configuration.source {
        case .userOverride: DesignColorTokens.accentCyan
        case .maintenanceRecord: DesignColorTokens.connectedGreen
        case .defaultStandard: DesignColorTokens.textSecondary
        }
    }
}
#endif
