#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 車両コンディション・性能総括画面のヘッダーカードです。
///
/// 車両名・型式・年式・解析セッション数・ローカル未保持件数・全体 PID カバレッジ・信頼度バッジを表示します。
struct MacOSVehicleConditionHeaderCard: View {
    /// 対象車両プロフィールです。
    let vehicleProfile: VehicleProfile?
    /// ヘッダー向けに整形されたサマリー情報です。
    let header: VehicleConditionSummaryPresentation.HeaderSummary
    /// 最新データへ再読込中かを示します。
    let isRefreshing: Bool
    /// 手動再読込要求時のコールバックです。
    let onRefresh: () -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// ヘッダーカードを描画します。
    ///
    /// 責務: 車両分類・カバレッジ/信頼度バッジ・KPI タイル・ローカル未保持注記を 1 枚の Content Card にまとめます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            titleAndBadgesRow
            metricsGrid
            if let missingNotice = header.locallyMissingNotice {
                missingSessionsBanner(missingNotice)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-vehicle-condition-header-card")
    }

    /// 車両名・型式/区分・カバレッジ/信頼度バッジ・更新状態の行です。
    private var titleAndBadgesRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: resolvedVehicleName)
                    .font(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                vehicleSubtitleRow
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            HStack(spacing: DesignSpacingTokens.sm) {
                if isRefreshing {
                    HStack(spacing: DesignSpacingTokens.xs) {
                        ProgressView()
                            .controlSize(.small)
                        Text("analysis.condition.header.refreshing")
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                } else {
                    Button("analysis.condition.action.refresh", systemImage: "arrow.clockwise", action: onRefresh)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(DesignColorTokens.accentCyan)
                }

                DesignStatusCapsuleBadge(
                    titleKey: header.coverageBadgeKey,
                    systemImage: "checklist",
                    foregroundColor: coverageColor,
                    backgroundColor: coverageColor.opacity(0.14)
                )
                DesignStatusCapsuleBadge(
                    titleKey: header.confidenceBadgeKey,
                    systemImage: "shield.lefthalf.filled",
                    foregroundColor: confidenceColor,
                    backgroundColor: confidenceColor.opacity(0.14)
                )
            }
        }
    }

    /// 車両型式・年式・動力構成・エネルギー源を並べた補助行です。
    private var vehicleSubtitleRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let engineModel = vehicleProfile?.engineModel, !engineModel.isEmpty {
                Text(verbatim: engineModel)
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            if let year = header.modelYear {
                Text(
                    verbatim: VehicleConditionLocalizedMessage(
                        key: "analysis.condition.header.model_year",
                        arguments: [.int(year)]
                    ).resolve(locale: locale)
                )
                .designNumericFont(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Text(LocalizedStringKey(header.powertrainKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
            ForEach(header.energySourceKeys, id: \.self) { key in
                DesignStatusCapsuleBadge(
                    titleKey: key,
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.backgroundGrouped
                )
            }
        }
    }

    /// 解析対象セッション数・基準 PID カバレッジ・参照世代を等幅数字タイルで並べます。
    private var metricsGrid: some View {
        LazyVGrid(
            columns: [
                GridItem(.adaptive(minimum: MacOSVehicleConditionSummaryMetrics.summaryTileMinWidth), spacing: DesignSpacingTokens.sm)
            ],
            spacing: DesignSpacingTokens.sm
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.condition.navigation.title",
                valueText: VehicleConditionLocalizedMessage(
                    key: "analysis.condition.header.analyzed_sessions",
                    arguments: [.int(header.analyzedSessionCount), .int(header.totalSessionCount)]
                ).resolve(locale: locale)
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.observation.coverage.label",
                valueText: VehicleConditionLocalizedMessage(
                    key: "analysis.condition.header.pid_coverage",
                    arguments: [.int(header.observedPIDCount), .int(header.baselineExpectedPIDCount)]
                ).resolve(locale: locale),
                badgeKey: header.coverageBadgeKey,
                badgeColor: coverageColor
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.condition.trend_summary.title",
                valueText: header.referenceGenerationMessage.resolve(locale: locale)
            )
        }
    }

    /// ローカル Raw 未保持セッションを母数外として透明に表示する注記バーです。
    ///
    /// 責務: 端末内 Raw 不在のセッション件数を隠さず、ユーザーへ理由を明示します。
    private func missingSessionsBanner(_ message: VehicleConditionLocalizedMessage) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "icloud.and.arrow.down")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text(verbatim: message.resolve(locale: locale))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
        .accessibilityIdentifier("macos-vehicle-condition-locally-missing-notice")
    }

    /// 車両名が未設定の場合は動力区分キーへフォールバックします。
    private var resolvedVehicleName: String {
        if let name = vehicleProfile?.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return name
        }
        return VehicleConditionLocalizedMessage(key: header.powertrainKey).resolve(locale: locale)
    }

    /// 全体 PID カバレッジ状態に対応するセマンティックカラーです。
    private var coverageColor: Color {
        switch header.overallCoverageStatus {
        case .sufficient: DesignColorTokens.connectedGreen
        case .partial: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.warningPeakOrange
        }
    }

    /// データ信頼度区分に対応するセマンティックカラーです。
    private var confidenceColor: Color {
        if header.dataConfidence >= 0.75 {
            return DesignColorTokens.connectedGreen
        }
        if header.dataConfidence >= 0.40 {
            return DesignColorTokens.accentCyan
        }
        return DesignColorTokens.warningPeakOrange
    }
}
#endif
