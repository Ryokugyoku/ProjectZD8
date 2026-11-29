#if os(macOS)
import SwiftUI

/// 1つの部品について、過去の作業を新しい順に並べるsheetです。
struct MacOSMaintenancePartHistoryView: View {
    /// 履歴を表示する部品です。
    let partID: MaintenanceCatalogPartID
    /// 新しい順の履歴です。
    let entries: [MaintenancePartHistoryEntry]
    /// 部品名と項目名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 閉じる時の処理です。
    let onClose: () -> Void

    /// 見出しと履歴の行を並べます。
    ///
    /// 責務: 履歴が空なら案内を出します。
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("maintenance.history.title").font(.caption).foregroundStyle(.secondary)
                    partName.font(.title2.weight(.bold))
                }
                Spacer()
                Button("maintenance.close", action: onClose).keyboardShortcut(.cancelAction)
            }
            .padding(metrics.cardPadding * 1.5)
            Divider()
            if entries.isEmpty {
                ContentUnavailableView("maintenance.history.empty", systemImage: "clock.arrow.circlepath")
            } else {
                ScrollView {
                    LazyVStack(spacing: metrics.cardSpacing) {
                        ForEach(entries) { entry in
                            MacOSMaintenancePartHistoryRow(entry: entry, partID: partID, catalog: catalog, metrics: metrics)
                        }
                    }
                    .padding(metrics.cardPadding * 1.5)
                }
            }
        }
        .frame(width: metrics.historySheetWidth, height: metrics.historySheetHeight)
    }

    /// 部品名です。カタログにない部品はIDをそのまま出します。
    @ViewBuilder
    private var partName: some View {
        if let part = catalog.part(for: partID) {
            Text(LocalizedStringKey(part.localizationKey))
        } else {
            Text(partID.rawValue)
        }
    }
}
#endif
