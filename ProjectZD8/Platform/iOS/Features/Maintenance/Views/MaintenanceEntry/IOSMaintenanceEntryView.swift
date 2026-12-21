#if os(iOS)
import SwiftUI
import ZD8Domain

/// 記録の始め方(最近の作業・定番の作業・領域から選ぶ・自由に記録)を選ぶシートです。
struct IOSMaintenanceEntryView: View {
    /// 選択車両で最近行った作業の入口です。
    let recentShortcuts: [MaintenanceEntryShortcut]
    /// 部品と作業の型の定義です。
    let catalog: MaintenanceCatalog
    /// 始め方を選んだ時の処理です。
    let onSelect: (MaintenanceEntryRequest) -> Void
    /// シートを閉じる環境の操作です。
    @Environment(\.dismiss) private var dismiss

    /// 始め方の一覧を描画します。
    ///
    /// 責務: 入口の並びと、選択・取り消しの接続だけを行います。
    var body: some View {
        NavigationStack {
            List {
                damageSection
                freeformSection
                shortcutSection(titleKey: "maintenance.entry.recent", shortcuts: recentShortcuts)
                shortcutSection(titleKey: "maintenance.entry.standard", shortcuts: MaintenanceEntryShortcuts.standard)
                areaSection
            }
            .navigationTitle("maintenance.entry.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("maintenance.cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .accessibilityIdentifier("ios-maintenance-entry")
    }

    /// 傷・へこみを記録する入口です。
    private var damageSection: some View {
        Section {
            Button { onSelect(.damage) } label: {
                Label("maintenance.entry.damage", systemImage: "exclamationmark.triangle")
            }
            .accessibilityIdentifier("ios-maintenance-entry-damage")
        }
    }

    /// 自由に記録する入口です。
    private var freeformSection: some View {
        Section {
            Button { onSelect(.freeform) } label: {
                Label("maintenance.entry.freeform", systemImage: "square.and.pencil")
            }
        }
    }

    /// 領域から部品を選ぶ入口です。
    private var areaSection: some View {
        Section {
            NavigationLink {
                IOSMaintenancePartPicker(catalog: catalog) { partID, workType in
                    onSelect(.part(partID, workType))
                }
            } label: {
                Label("maintenance.entry.by_area", systemImage: "list.bullet.indent")
            }
        }
    }

    /// 作業の入口の一覧です。入口がなければ何も出しません。
    ///
    /// 責務: 見出しつきで、入口ごとの選択ボタンを並べます。
    /// - Parameters:
    ///   - titleKey: 見出しのローカライズキー。
    ///   - shortcuts: 並べる入口。
    /// - Returns: 入口のセクション。
    @ViewBuilder
    private func shortcutSection(titleKey: String, shortcuts: [MaintenanceEntryShortcut]) -> some View {
        if !shortcuts.isEmpty {
            Section(LocalizedStringKey(titleKey)) {
                ForEach(shortcuts, id: \.id) { shortcut in
                    Button(LocalizedStringKey(shortcut.localizationKey)) {
                        onSelect(.shortcut(shortcut))
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
    }
}
#endif
