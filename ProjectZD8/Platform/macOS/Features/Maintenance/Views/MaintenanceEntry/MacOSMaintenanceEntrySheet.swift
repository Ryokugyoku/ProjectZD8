#if os(macOS)
import SwiftUI

/// 記録の始め方を選ぶsheetです。最近の作業、定番の作業、領域から選ぶ、自由に記録を並べます。
struct MacOSMaintenanceEntrySheet: View {
    /// 整備の状態です。
    let state: MaintenanceState
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// sheetを閉じる処理です。
    @Environment(\.dismiss) private var dismiss

    /// 見出しと入口の区画を縦に並べます。
    ///
    /// 責務: 入口を選んだら `createRequested` を送ってsheetを閉じます。
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("maintenance.entry.title").font(.title2.weight(.bold))
                Spacer()
                Button("maintenance.close") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(metrics.editorPadding * 0.7)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.editorSpacing) {
                    Button { start(.damage) } label: { Label("maintenance.entry.damage", systemImage: "exclamationmark.triangle") }
                        .accessibilityIdentifier("macos-maintenance-entry-damage")
                    if !state.recentShortcuts.isEmpty {
                        shortcutSection(titleKey: "maintenance.entry.recent", shortcuts: state.recentShortcuts)
                    }
                    shortcutSection(titleKey: "maintenance.entry.standard", shortcuts: MaintenanceEntryShortcuts.standard)
                    areaSection
                    Button { start(.freeform) } label: { Label("maintenance.entry.freeform", systemImage: "square.and.pencil") }
                }
                .padding(metrics.editorPadding * 0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(width: metrics.entrySheetWidth, height: metrics.entrySheetHeight)
    }

    /// 作業の入口の一覧です。
    private func shortcutSection(titleKey: String, shortcuts: [MaintenanceEntryShortcut]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(titleKey)).font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150 * metrics.scale), alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(shortcuts, id: \.id) { shortcut in
                    Button(LocalizedStringKey(shortcut.localizationKey)) { start(.shortcut(shortcut)) }
                }
            }
        }
    }

    /// 領域から部品と作業の型を選ぶ区画です。
    private var areaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("maintenance.entry.by_area").font(.headline)
            MacOSMaintenancePartSelector(catalog: state.catalog, metrics: metrics) { partID, workType in
                start(.part(partID, workType))
            }
        }
    }

    /// 入口を選んで入力を始め、sheetを閉じます。
    private func start(_ request: MaintenanceEntryRequest) {
        send(.createRequested(request))
        dismiss()
    }
}
#endif
