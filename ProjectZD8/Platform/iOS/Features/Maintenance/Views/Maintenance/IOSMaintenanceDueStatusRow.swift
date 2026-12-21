#if os(iOS)
import SwiftUI
import ZD8Domain

/// メンテナンス状況の 1 部品分の行です。押すと部品別履歴を開きます。
struct IOSMaintenanceDueStatusRow: View {
    /// 表示する状況です。
    let status: MaintenanceDueStatus
    /// 部品の表示名のローカライズキーです。カタログにない部品は nil です。
    let partLocalizationKey: String?
    /// 行を押した時の処理です。
    let onSelect: () -> Void

    /// 段階のインジケータ、部品名、残りの距離と日数を並べます。
    ///
    /// 責務: 状況 1 件を、段階カラーと等幅数値つきの 1 行として描画します。
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: DesignSpacingTokens.md) {
                Circle()
                    .fill(status.level.color)
                    .frame(width: IOSMaintenanceMetrics.dueIndicatorSize, height: IOSMaintenanceMetrics.dueIndicatorSize)
                VStack(alignment: .leading, spacing: 2) {
                    partName
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(LocalizedStringKey(status.level.localizationKey))
                        .font(DesignTypographyTokens.caption.weight(.medium))
                        .foregroundStyle(status.level.color)
                }
                Spacer(minLength: DesignSpacingTokens.sm)
                remaining
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            .frame(minHeight: IOSMaintenanceMetrics.dueRowMinHeight)
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 部品の表示名です。カタログにない部品は ID をそのまま出します。
    @ViewBuilder
    private var partName: some View {
        if let key = partLocalizationKey {
            Text(LocalizedStringKey(key))
        } else {
            Text(status.partID.rawValue)
        }
    }

    /// 残りの距離と日数です。ない方は出しません。
    private var remaining: some View {
        VStack(alignment: .trailing, spacing: 2) {
            if let distance = MaintenanceDueRemainingDescription.distance(for: status) {
                IOSMaintenanceDueRemainingLabel(remaining: distance)
            }
            if let days = MaintenanceDueRemainingDescription.days(for: status) {
                IOSMaintenanceDueRemainingLabel(remaining: days)
            }
        }
        .designNumericFont(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
    }
}
#endif
