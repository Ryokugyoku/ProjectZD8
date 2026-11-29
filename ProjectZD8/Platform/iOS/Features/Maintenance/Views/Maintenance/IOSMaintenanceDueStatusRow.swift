#if os(iOS)
import SwiftUI

/// メンテナンス状況の1部品分の行です。押すと部品別履歴を開きます。
struct IOSMaintenanceDueStatusRow: View {
    /// 表示する状況です。
    let status: MaintenanceDueStatus
    /// 部品の表示名のローカライズキーです。カタログにない部品は nil です。
    let partLocalizationKey: String?
    /// 行を押した時の処理です。
    let onSelect: () -> Void

    /// 段階の丸、部品名、残りの距離と日数を並べます。
    ///
    /// 責務: 状況1件を、段階の色つきの1行にします。
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: IOSMaintenanceMetrics.chipSpacing) {
                Circle()
                    .fill(status.level.color)
                    .frame(width: IOSMaintenanceMetrics.dueIndicatorSize, height: IOSMaintenanceMetrics.dueIndicatorSize)
                VStack(alignment: .leading, spacing: 2) {
                    partName.font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(LocalizedStringKey(status.level.localizationKey))
                        .font(.caption)
                        .foregroundStyle(status.level.color)
                }
                Spacer()
                remaining
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .frame(minHeight: IOSMaintenanceMetrics.dueRowMinHeight)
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
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
#endif
