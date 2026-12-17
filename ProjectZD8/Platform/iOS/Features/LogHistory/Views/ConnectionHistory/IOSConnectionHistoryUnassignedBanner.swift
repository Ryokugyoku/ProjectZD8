#if os(iOS)
import SwiftUI

/// 車両未紐付けログが存在することをオレンジ色で強調し、紐付けシートへの導線を提供するバナー行です。
struct IOSConnectionHistoryUnassignedBanner: View {
    /// 車両不明ログの現在警告状態です。
    let warning: VehicleUnknownSessionWarning
    /// 紐付け導線または再試行操作を通知します。
    let onAction: (VehicleUnknownSessionWarningPrimaryAction) -> Void

    /// 件数警告または読込失敗のバナーを描画します。
    ///
    /// 責務: 未紐付けログの存在を注意喚起し、登録済み車両への紐付けまたは再読込操作を呼び出します。
    @ViewBuilder
    var body: some View {
        switch warning {
        case .hidden:
            EmptyView()
        case let .sessions(count):
            bannerRow(
                message: Text("history.unassigned.banner.count \(count)").monospacedDigit(),
                buttonTitleKey: "history.unassigned.banner.action",
                action: .reviewSessions
            )
        case .loadFailed:
            bannerRow(
                message: Text("vehicle_unknown.warning.failure.title"),
                buttonTitleKey: "history.error.retry",
                action: .retryLoading
            )
        }
    }

    /// 共通の注意バナー行を構築します。
    ///
    /// 責務: オレンジ色の警告アイコン、説明文、シアン色の主要ボタンを1行へ配置します。
    /// - Parameters:
    ///   - message: 表示する警告文言ビュー。
    ///   - buttonTitleKey: 右端ボタンのローカライズキー。
    ///   - action: ボタン押下時に通知する操作。
    /// - Returns: 未紐付け通知の1行ビュー。
    private func bannerRow(
        message: Text,
        buttonTitleKey: LocalizedStringKey,
        action: VehicleUnknownSessionWarningPrimaryAction
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .frame(width: 34, height: 34)
                .background(
                    DesignColorTokens.warningPeakOrange.opacity(0.14),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                )
            message
                .font(DesignTypographyTokens.footnote.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            Button(buttonTitleKey) {
                onAction(action)
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-unassigned-banner")
    }
}
#endif
