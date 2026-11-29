#if os(iOS)
import SwiftUI

/// 部品ごとのメンテナンス状況を並べるカードです。
struct IOSMaintenanceDueStatusSection: View {
    /// 急ぐ順に並んだ状況です。
    let statuses: [MaintenanceDueStatus]
    /// 部品の表示名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 部品の行を押した時に、その部品を渡す処理です。
    let onSelect: (MaintenanceCatalogPartID) -> Void

    /// 状況がある時だけ、見出しと行を描画します。
    ///
    /// 責務: 状況の行を縦に並べます。状況がなければ何も出しません。
    @ViewBuilder
    var body: some View {
        if !statuses.isEmpty {
            VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.cardSpacing) {
                Text("maintenance.due.title")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(statuses, id: \.partID) { status in
                    IOSMaintenanceDueStatusRow(
                        status: status,
                        partLocalizationKey: catalog.part(for: status.partID)?.localizationKey,
                        onSelect: { onSelect(status.partID) }
                    )
                }
            }
            .padding(IOSMaintenanceMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.cardCornerRadius, style: .continuous))
        }
    }
}
#endif
