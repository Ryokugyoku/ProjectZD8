#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS のセッション詳細で、取得負荷と実測更新レートを振り返る 4 カラム横並び KPI カード群です。
///
/// 誤報防止4条件が成立したときのみ主指標をオレンジで強調し、注意ボックスと「車両 PID 設定を見直す」導線を表示します。
struct MacOSConnectionSessionDetailLoadCard: View {
    /// 表示用の取得負荷・実測レートモデルです。
    let presentation: ConnectionSessionDetailLoadPresentation
    /// 「車両 PID 設定を見直す」ボタン押下時に該当車両の PID 設定を開くコールバックです。
    let onReviewPIDSettings: ((VehicleID) -> Void)?

    /// 見出し・4 カラム横並び KPI グリッド・条件付き注意ボックスと PID 見直しボタンを描画します。
    ///
    /// 責務: #25 macOS 4 カラム構成に基づき、等幅数字・Content Card 層・限定アクセントで描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            headerRow
            kpiGrid
            if presentation.isRateDegradedOrHighLoad {
                degradedNoticeBox
            }
            if let estimationFootnoteKey = presentation.estimationFootnoteKey {
                estimationFootnote(key: estimationFootnoteKey)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-load-card")
    }

    /// セクション見出しと状態バッジ行です。
    private var headerRow: some View {
        let badgeColor = presentation.isRateDegradedOrHighLoad
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.accentCyan
        return HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(presentation.sectionTitleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(LocalizedStringKey(presentation.statusBadgeKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(badgeColor)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 2)
                .background(badgeColor.opacity(0.12), in: Capsule())
            Spacer(minLength: 0)
        }
    }

    /// 4 カラム横並びの KPI グリッドです。
    private var kpiGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 150), spacing: DesignSpacingTokens.md)],
            spacing: DesignSpacingTokens.md
        ) {
            kpiCard(
                titleKey: "history.detail.load.high_rate.title",
                valueText: presentation.highRateValueText,
                unitText: presentation.highRateUnitText,
                unitKey: nil,
                systemImage: "waveform.path.ecg",
                isPrimaryAlert: presentation.isRateDegradedOrHighLoad,
                accessibilityID: "macos-history-load-high-rate"
            )
            kpiCard(
                titleKey: "history.detail.load.round_duration.title",
                valueText: presentation.averageRoundValueText,
                unitText: presentation.averageRoundUnitText,
                unitKey: nil,
                systemImage: "clock.arrow.2.circlepath",
                isPrimaryAlert: presentation.isRateDegradedOrHighLoad,
                accessibilityID: "macos-history-load-round-duration"
            )
            kpiCard(
                titleKey: "history.detail.load.valid_elapsed.title",
                valueText: presentation.validElapsedText,
                unitText: "",
                unitKey: nil,
                systemImage: "timer",
                isPrimaryAlert: false,
                accessibilityID: "macos-history-load-valid-elapsed"
            )
            kpiCard(
                titleKey: "history.detail.load.completed_batches.title",
                valueText: presentation.completedBatchCountText,
                unitText: "",
                unitKey: presentation.completedBatchCountUnitKey,
                systemImage: "square.stack.3d.up.fill",
                isPrimaryAlert: false,
                accessibilityID: "macos-history-load-completed-batches"
            )
        }
    }

    /// 1 件の負荷 KPI カードを構築します。
    ///
    /// 責務: 見出し・アイコン・等幅数値・単位を統一カードサーフェスへ配置します。
    private func kpiCard(
        titleKey: String,
        valueText: String,
        unitText: String,
        unitKey: String?,
        systemImage: String,
        isPrimaryAlert: Bool,
        accessibilityID: String
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        let accentColor = isPrimaryAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
        let valueColor = isPrimaryAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: systemImage)
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)
            }
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: valueText)
                    .designNumericFont(DesignTypographyTokens.kpiValue)
                    .foregroundStyle(valueColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !unitText.isEmpty {
                    Text(verbatim: unitText)
                        .font(DesignTypographyTokens.kpiUnit)
                        .foregroundStyle(isPrimaryAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
                        .lineLimit(1)
                } else if let unitKey {
                    Text(LocalizedStringKey(unitKey))
                        .font(DesignTypographyTokens.kpiUnit)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .overlay {
            if isPrimaryAlert {
                shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.65), lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityID)
    }

    /// 4条件ガード成立時のみ表示するオレンジ注意ボックスと「車両 PID 設定を見直す」導線です。
    private var degradedNoticeBox: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            WarningTriangleIcon(
                size: MacOSConnectionHistoryMetrics.warningIconSize,
                color: DesignColorTokens.warningPeakOrange
            )
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                if let noticeTitleKey = presentation.noticeTitleKey {
                    Text(LocalizedStringKey(noticeTitleKey))
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                if let noticeBodyKey = presentation.noticeBodyKey {
                    Text(LocalizedStringKey(noticeBodyKey))
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: DesignSpacingTokens.md)
            if let vehicleID = presentation.reviewPIDSettingsVehicleID,
               let actionKey = presentation.reviewPIDSettingsActionKey,
               let onReviewPIDSettings {
                Button {
                    onReviewPIDSettings(vehicleID)
                } label: {
                    Label(LocalizedStringKey(actionKey), systemImage: "slider.horizontal.3")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-history-load-review-pid-settings")
            }
        }
        .padding(DesignSpacingTokens.lg)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-load-notice-box")
    }

    /// Raw ログから遅延推定された要約である場合の控えめな注記行です。
    ///
    /// 責務: 推定値の前提（高頻度 PID 応答なし区間や失敗バッチとの差異）をカード下部へ控えめに表示します。
    /// - Parameter key: 表示する注記文言のローカライズキー。
    private func estimationFootnote(key: String) -> some View {
        Text(LocalizedStringKey(key))
            .font(DesignTypographyTokens.footnote)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("macos-history-load-estimated-note")
    }
}
#endif
