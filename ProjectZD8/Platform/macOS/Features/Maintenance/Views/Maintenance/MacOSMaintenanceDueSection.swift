#if os(macOS)
import SwiftUI

/// メンテナンス状況です。部品ごとの前回からの経過と次回目安を並べ、押すと部品別履歴を開きます。
struct MacOSMaintenanceDueSection: View {
    /// 急ぐ順の状況です。
    let statuses: [MaintenanceDueStatus]
    /// 部品名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 部品が押された時の処理です。
    let onSelect: (MaintenanceCatalogPartID) -> Void

    /// 見出しと状況の行を並べます。
    ///
    /// 責務: 状況が1件もなければ何も描画しません。
    var body: some View {
        if !statuses.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("maintenance.due.title").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(statuses, id: \.partID) { status in
                    row(status)
                }
            }
        }
    }

    /// 状況1件の行です。
    private func row(_ status: MaintenanceDueStatus) -> some View {
        Button { onSelect(status.partID) } label: {
            HStack(spacing: 8) {
                Image(systemName: status.level.macOSSymbolName).foregroundStyle(status.level.macOSColor)
                VStack(alignment: .leading, spacing: 2) {
                    partName(status.partID).font(.callout).lineLimit(1)
                    remaining(status).font(.caption).foregroundStyle(status.level.macOSColor)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(8 * metrics.scale)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 部品名です。カタログにない部品はIDをそのまま出します。
    @ViewBuilder
    private func partName(_ id: MaintenanceCatalogPartID) -> some View {
        if let part = catalog.part(for: id) {
            Text(LocalizedStringKey(part.localizationKey))
        } else {
            Text(id.rawValue)
        }
    }

    /// 残り距離と残り日数です。超過は文言の側で表します。
    private func remaining(_ status: MaintenanceDueStatus) -> some View {
        HStack(spacing: 8) {
            if let distance = MaintenanceDueRemainingDescription.distance(for: status) {
                MacOSMaintenanceDueRemainingLabel(remaining: distance)
            }
            if let days = MaintenanceDueRemainingDescription.days(for: status) {
                MacOSMaintenanceDueRemainingLabel(remaining: days)
            }
        }
    }
}
#endif
