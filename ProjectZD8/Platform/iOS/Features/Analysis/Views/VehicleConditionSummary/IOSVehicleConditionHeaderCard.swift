#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の車両コンディション・性能総括画面で車両識別・解析件数・ローカル未保持件数・PID カバレッジ・信頼度を示すヘッダーカードです。
struct IOSVehicleConditionHeaderCard: View {
    /// 読み込まれた車両プロフィールです（未読込時は `nil`）。
    let vehicleProfile: VehicleProfile?
    /// 整形済みのヘッダーサマリーです。
    let header: VehicleConditionSummaryPresentation.HeaderSummary
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 車両見出し・カバレッジ＆信頼度タイル・参照世代とローカル未保持注記を描画します。
    ///
    /// 責務: 車両分類とデータ信頼性を等幅数字とバッジで透明に表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.cardSpacing) {
            vehicleTitleRow
            Divider()
            summaryTiles
            referenceFooter
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
        .accessibilityIdentifier("ios-vehicle-condition-header")
    }

    /// 車両名・型式・年式・一般分類と信頼度バッジの上段行です。
    private var vehicleTitleRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: "car.2.fill")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(
                    width: IOSVehicleConditionSummaryMetrics.iconContainerSize,
                    height: IOSVehicleConditionSummaryMetrics.iconContainerSize
                )
                .background(
                    DesignColorTokens.accentCyan.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity),
                    in: DesignRadiusTokens.shape(IOSVehicleConditionSummaryMetrics.badgeCornerRadius)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
                vehicleNameText
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                classificationLine
            }
            Spacer(minLength: 0)
            confidenceBadge
        }
    }

    /// 車両名（未設定時はパワートレイン分類）です。
    @ViewBuilder
    private var vehicleNameText: some View {
        if let name = vehicleProfile?.name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(verbatim: name)
        } else {
            Text(LocalizedStringKey(header.powertrainKey))
        }
    }

    /// 型式・年式・一般分類の補助テキストです。
    private var classificationLine: some View {
        let components = classificationParts
        return Text(verbatim: components.joined(separator: " · "))
            .designNumericFont(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 型式・年式・パワートレイン・エネルギー源を結合用に解決した配列です。
    private var classificationParts: [String] {
        var parts: [String] = []
        if let engineModel = vehicleProfile?.engineModel,
           !engineModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append(engineModel)
        }
        if let modelYear = header.modelYear {
            parts.append(
                VehicleConditionLocalizedMessage(
                    key: "analysis.condition.header.model_year",
                    arguments: [.int(modelYear)]
                ).resolve(locale: locale)
            )
        }
        parts.append(VehicleConditionLocalizedMessage(key: header.powertrainKey).resolve(locale: locale))
        for energyKey in header.energySourceKeys {
            parts.append(VehicleConditionLocalizedMessage(key: energyKey).resolve(locale: locale))
        }
        return parts
    }

    /// スコアとは独立したデータ信頼度バッジです。
    private var confidenceBadge: some View {
        let color = confidenceColor
        let percentText = header.dataConfidence.formatted(
            .percent.precision(.fractionLength(0)).locale(locale)
        )
        return VStack(alignment: .trailing, spacing: 2) {
            DesignStatusCapsuleBadge(
                titleKey: header.confidenceBadgeKey,
                foregroundColor: color,
                backgroundColor: color.opacity(IOSVehicleConditionSummaryMetrics.badgeBackgroundOpacity)
            )
            Text(verbatim: percentText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// 解析セッション数と全体 PID カバレッジの 2 列タイルです。
    private var summaryTiles: some View {
        LazyVGrid(
            columns: [GridItem(.flexible()), GridItem(.flexible())],
            spacing: IOSVehicleConditionSummaryMetrics.tileSpacing
        ) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.condition.navigation.title",
                valueText: VehicleConditionLocalizedMessage(
                    key: "analysis.condition.header.analyzed_sessions",
                    arguments: [
                        .int(header.analyzedSessionCount),
                        .int(header.totalSessionCount)
                    ]
                ).resolve(locale: locale)
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.observation.coverage.label",
                valueText: VehicleConditionLocalizedMessage(
                    key: "analysis.condition.header.pid_coverage",
                    arguments: [
                        .int(header.observedPIDCount),
                        .int(header.baselineExpectedPIDCount)
                    ]
                ).resolve(locale: locale),
                badgeKey: header.coverageBadgeKey,
                badgeColor: coverageColor
            )
        }
    }

    /// 参照世代・ローカル未保持件数（0 件超時）の透明表示フッターです。
    private var referenceFooter: some View {
        VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.rowSpacing) {
            Label {
                Text(verbatim: header.referenceGenerationMessage.resolve(locale: locale))
            } icon: {
                Image(systemName: "clock.arrow.2.circlepath")
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            .designNumericFont(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)

            if header.locallyMissingSessionCount > 0, let notice = header.locallyMissingNotice {
                Label {
                    Text(verbatim: notice.resolve(locale: locale))
                } icon: {
                    Image(systemName: "icloud.and.arrow.down")
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                }
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// 全体 PID カバレッジに応じたアクセント色です。
    private var coverageColor: Color {
        switch header.overallCoverageStatus {
        case .sufficient: DesignColorTokens.connectedGreen
        case .partial: DesignColorTokens.accentCyan
        case .insufficientData: DesignColorTokens.warningPeakOrange
        }
    }

    /// データ信頼度水準に応じたアクセント色です。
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
