#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部品ごとの作業履歴を新しい順に見るシートです。
struct IOSMaintenancePartHistoryView: View {
    /// 履歴を見ている部品です。
    let partID: MaintenanceCatalogPartID?
    /// 履歴の一覧です。
    let entries: [MaintenancePartHistoryEntry]
    /// 部品と項目の表示名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// シートを閉じた時の処理です。
    let onClose: () -> Void

    /// 履歴の一覧、または履歴がない時の案内を描画します。
    ///
    /// 責務: 履歴の行を並べ、閉じる操作を送ります。
    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    ContentUnavailableView("maintenance.history.empty", systemImage: "clock.arrow.circlepath")
                } else {
                    List(entries) { entry in
                        IOSMaintenancePartHistoryEntryRow(entry: entry, partID: partID, catalog: catalog)
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("maintenance.close", action: onClose)
                }
            }
        }
        .accessibilityIdentifier("ios-maintenance-part-history")
    }

    /// 部品の表示名の題です。カタログにない部品は「部品別履歴」です。
    private var title: LocalizedStringKey {
        guard let partID, let part = catalog.part(for: partID) else { return "maintenance.history.title" }
        return LocalizedStringKey(part.localizationKey)
    }
}
#endif
