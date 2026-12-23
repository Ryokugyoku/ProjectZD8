#if os(macOS)
import SwiftUI
import ZD8Domain

/// 始動側（バッテリー側）と充電側（オルタネーター側）の電圧傾向を切り分けて表示するカードです。
struct MacOSElectricalAnalysisSourceIsolationCard: View {
    /// 電源/充電切り分けセクションデータです。
    let section: ElectricalAnalysisPresentation.SourceIsolationSection

    /// 始動側 vs 充電側傾向切り分けカードを描画します。
    ///
    /// 責務: バッテリー側とオルタネーター側の客観的観察ステータス・要約・該当件数を左右比較で表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 280), spacing: MacOSAnalysisMetrics.gridSpacing)],
                spacing: MacOSAnalysisMetrics.gridSpacing
            ) {
                startingSidePane
                chargingSidePane
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-electrical-source-isolation-card")
    }

    /// 見出しと `ⓘ` ボタンのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey("analysis.electrical.source_isolation.title"))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: DesignSpacingTokens.sm)
            MacOSElectricalAnalysisInspectorButton(
                inspector: section.inspector,
                id: "electrical-source-isolation"
            )
        }
    }

    /// 始動側（バッテリー側）の観察ペインです。
    private var startingSidePane: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Label(LocalizedStringKey("analysis.electrical.isolation.starting_side"), systemImage: "battery.100")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: section.batteryStatusKey,
                    foregroundColor: statusColor(section.batteryStatus),
                    backgroundColor: statusColor(section.batteryStatus).opacity(0.14)
                )
            }
            Text(LocalizedStringKey(section.batterySummaryKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            DesignInlineReferenceRow(
                titleKey: "analysis.electrical.isolation.low_starting_sessions",
                valueText: "\(section.lowStartingVoltageSessionCount)"
            )
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 充電側（オルタネーター側）の観察ペインです。
    private var chargingSidePane: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Label(LocalizedStringKey("analysis.electrical.isolation.charging_side"), systemImage: "bolt.car")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                DesignStatusCapsuleBadge(
                    titleKey: section.alternatorStatusKey,
                    foregroundColor: statusColor(section.alternatorStatus),
                    backgroundColor: statusColor(section.alternatorStatus).opacity(0.14)
                )
            }
            Text(LocalizedStringKey(section.alternatorSummaryKey))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: DesignSpacingTokens.md) {
                DesignInlineReferenceRow(
                    titleKey: "analysis.electrical.isolation.low_charging_sessions",
                    valueText: "\(section.lowChargingVoltageSessionCount)"
                )
                DesignInlineReferenceRow(
                    titleKey: "analysis.electrical.isolation.high_charging_sessions",
                    valueText: "\(section.highChargingVoltageSessionCount)"
                )
            }
            if section.isChargingVoltageUnstableObserved {
                DesignStatusCapsuleBadge(
                    titleKey: "analysis.electrical.isolation.unstable_observed",
                    systemImage: "waveform.path.ecg",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14)
                )
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(DesignColorTokens.backgroundGrouped, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
    }

    /// 観察ステータスに応じた配色を返します。
    private func statusColor(
        _ status: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus
    ) -> Color {
        switch status {
        case .insufficientData: DesignColorTokens.textSecondary
        case .stable: DesignColorTokens.connectedGreen
        case .attentionRecommended: DesignColorTokens.warningPeakOrange
        }
    }
}
#endif
