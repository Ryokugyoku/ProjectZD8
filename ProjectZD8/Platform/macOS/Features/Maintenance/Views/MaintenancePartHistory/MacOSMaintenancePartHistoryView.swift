#if os(macOS)
import SwiftUI
import ZD8Domain

/// 1 つの部品について、過去の作業を新しい順に並べるシートです。
struct MacOSMaintenancePartHistoryView: View {
    /// 履歴を表示する部品です。
    let partID: MaintenanceCatalogPartID
    /// 新しい順の履歴です。
    let entries: [MaintenancePartHistoryEntry]
    /// 部品名と項目名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 閉じる時の処理です。
    let onClose: () -> Void

    /// 見出しと履歴の行を並べます。
    ///
    /// 責務: 履歴が空なら案内を出し、履歴があれば新しい順にカード表示します。
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("maintenance.history.title")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    partName
                        .font(DesignTypographyTokens.sectionTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                Spacer()
                Button("maintenance.close", action: onClose)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(DesignSpacingTokens.lg)
            Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
            if entries.isEmpty {
                ContentUnavailableView("maintenance.history.empty", systemImage: "clock.arrow.circlepath")
            } else {
                ScrollView {
                    LazyVStack(spacing: DesignSpacingTokens.md) {
                        ForEach(entries) { entry in
                            MacOSMaintenancePartHistoryRow(entry: entry, partID: partID, catalog: catalog)
                        }
                    }
                    .padding(DesignSpacingTokens.lg)
                }
            }
        }
        .background(DesignColorTokens.backgroundGrouped)
        .frame(
            minWidth: MacOSMaintenanceMetrics.historySheetMinWidth,
            idealWidth: MacOSMaintenanceMetrics.historySheetIdealWidth,
            maxWidth: MacOSMaintenanceMetrics.historySheetMaxWidth,
            minHeight: MacOSMaintenanceMetrics.historySheetMinHeight,
            idealHeight: MacOSMaintenanceMetrics.historySheetIdealHeight,
            maxHeight: MacOSMaintenanceMetrics.historySheetMaxHeight
        )
    }

    /// 部品名です。カタログにない部品は ID をそのまま出します。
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
