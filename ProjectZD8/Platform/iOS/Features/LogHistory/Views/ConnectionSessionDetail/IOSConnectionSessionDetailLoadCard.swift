#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション詳細で、取得負荷と実測更新レートを振り返るテレメトリ・ワークステーション形式のカードです。
///
/// 誤報防止4条件が成立したときのみ主指標をオレンジで強調し、注意ボックスと「車両 PID 設定を見直す」導線を表示します。
struct IOSConnectionSessionDetailLoadCard: View {
    /// 表示用の取得負荷・実測レートモデルです。
    let presentation: ConnectionSessionDetailLoadPresentation
    /// 「車両 PID 設定を見直す」ボタン押下時に該当車両の PID 設定を開くコールバックです。
    let onReviewPIDSettings: ((VehicleID) -> Void)?

    /// Dynamic Type の現在サイズです。
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 主指標2列タイル・副指標行・条件付き注意ボックスと PID 見直しボタンを描画します。
    ///
    /// 責務: #25 iOS 案2（テレメトリ・ワークステーション形式）に基づき、等幅数字・二層分離・限定アクセントで描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            headerRow
            primaryMetricsGrid
            secondaryMetricsRow
            if presentation.isRateDegradedOrHighLoad {
                degradedNoticeBox
            }
            if let estimationFootnoteKey = presentation.estimationFootnoteKey {
                estimationFootnote(key: estimationFootnoteKey)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-load-card")
    }

    /// ステータスバッジ行です。
    private var headerRow: some View {
        let badgeColor = presentation.isRateDegradedOrHighLoad
            ? DesignColorTokens.warningPeakOrange
            : DesignColorTokens.accentCyan
        return HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(presentation.statusBadgeKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(badgeColor)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 3)
                .background(badgeColor.opacity(0.12), in: Capsule())
            Spacer(minLength: 0)
        }
    }

    /// 主指標（実測高頻度レート Hz・平均周回時間 s）の2列ワークステーションタイルです。
    private var primaryMetricsGrid: some View {
        let columns = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible(), spacing: DesignSpacingTokens.sm, alignment: .top)]
            : [
                GridItem(.flexible(), spacing: DesignSpacingTokens.sm, alignment: .top),
                GridItem(.flexible(), spacing: DesignSpacingTokens.sm, alignment: .top)
            ]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: DesignSpacingTokens.sm) {
            primaryTile(
                titleKey: "history.detail.load.high_rate.title",
                valueText: presentation.highRateValueText,
                unitText: presentation.highRateUnitText,
                systemImage: "waveform.path.ecg",
                accessibilityID: "ios-history-load-high-rate"
            )
            primaryTile(
                titleKey: "history.detail.load.round_duration.title",
                valueText: presentation.averageRoundValueText,
                unitText: presentation.averageRoundUnitText,
                systemImage: "clock.arrow.2.circlepath",
                accessibilityID: "ios-history-load-round-duration"
            )
        }
    }

    /// 1件の主指標タイルを構築します。
    ///
    /// 責務: 等幅数値・単位・アイコンをワークステーション風の枠付きタイルへ配置し、レート低下時のみオレンジで強調します。
    private func primaryTile(
        titleKey: String,
        valueText: String,
        unitText: String,
        systemImage: String,
        accessibilityID: String
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        let isAlert = presentation.isRateDegradedOrHighLoad
        let accentColor = isAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.accentCyan
        let valueColor = isAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary
        let borderColor = isAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.separatorSubtle

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: systemImage)
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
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
                        .foregroundStyle(isAlert ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundGrouped, in: shape)
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: isAlert ? 1.5 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityID)
    }

    /// 副指標（有効計測時間・完了バッチ数）のコンパクト行です。
    private var secondaryMetricsRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            secondaryItem(
                titleKey: "history.detail.load.valid_elapsed.title",
                valueText: presentation.validElapsedText,
                unitKey: nil,
                accessibilityID: "ios-history-load-valid-elapsed"
            )
            Divider()
            secondaryItem(
                titleKey: "history.detail.load.completed_batches.title",
                valueText: presentation.completedBatchCountText,
                unitKey: presentation.completedBatchCountUnitKey,
                accessibilityID: "ios-history-load-completed-batches"
            )
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 1件の副指標セルを構築します。
    ///
    /// 責務: 副指標の見出しと等幅数値を縦に整列して表示します。
    private func secondaryItem(
        titleKey: String,
        valueText: String,
        unitKey: String?,
        accessibilityID: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(verbatim: valueText)
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                if let unitKey {
                    Text(LocalizedStringKey(unitKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(accessibilityID)
    }

    /// 4条件ガード成立時のみ表示するオレンジ注意ボックスと「車両 PID 設定を見直す」導線です。
    private var degradedNoticeBox: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                WarningTriangleIcon(size: 18)
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    if let noticeTitleKey = presentation.noticeTitleKey {
                        Text(LocalizedStringKey(noticeTitleKey))
                            .font(DesignTypographyTokens.subheadline.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                    }
                    if let noticeBodyKey = presentation.noticeBodyKey {
                        Text(LocalizedStringKey(noticeBodyKey))
                            .font(DesignTypographyTokens.footnote)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let vehicleID = presentation.reviewPIDSettingsVehicleID,
               let actionKey = presentation.reviewPIDSettingsActionKey,
               let onReviewPIDSettings {
                Button {
                    onReviewPIDSettings(vehicleID)
                } label: {
                    Label(LocalizedStringKey(actionKey), systemImage: "slider.horizontal.3")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-history-load-review-pid-settings")
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.28), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-load-notice-box")
    }

    /// Rawログからの遅延推定値であることを伝える控えめな補足注記です。
    ///
    /// 責務: 推定値と実測値の差異可能性をセカンダリ色でカード下部に表示します。
    private func estimationFootnote(key: String) -> some View {
        Text(LocalizedStringKey(key))
            .font(DesignTypographyTokens.footnote)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("ios-history-load-estimated-note")
    }
}
#endif
