#if os(macOS)
import SwiftUI

/// 記録の始め方を選ぶシートです。最近の作業、定番の作業、領域から選ぶ、自由に記録を並べます。
struct MacOSMaintenanceEntrySheet: View {
    /// 整備の状態です。
    let state: MaintenanceState
    /// 入口を選んだ時の通知先です。
    let onSelect: (MaintenanceEntryRequest) -> Void

    /// シートを閉じる処理です。
    @Environment(\.dismiss) private var dismiss

    /// 見出しと入口の区画を縦に並べます。
    ///
    /// 責務: 入口を選んだら親へ通知し、シート完了後に新規作成へ遷移させます。
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("maintenance.entry.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Button("maintenance.close") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(DesignSpacingTokens.lg)
            Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    quickActions
                    if !state.recentShortcuts.isEmpty {
                        shortcutSection(titleKey: "maintenance.entry.recent", shortcuts: state.recentShortcuts)
                    }
                    shortcutSection(titleKey: "maintenance.entry.standard", shortcuts: MaintenanceEntryShortcuts.standard)
                    areaSection
                }
                .padding(DesignSpacingTokens.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(DesignColorTokens.backgroundGrouped)
        .frame(
            minWidth: MacOSMaintenanceMetrics.entrySheetMinWidth,
            idealWidth: MacOSMaintenanceMetrics.entrySheetIdealWidth,
            maxWidth: MacOSMaintenanceMetrics.entrySheetMaxWidth,
            minHeight: MacOSMaintenanceMetrics.entrySheetMinHeight,
            idealHeight: MacOSMaintenanceMetrics.entrySheetIdealHeight,
            maxHeight: MacOSMaintenanceMetrics.entrySheetMaxHeight
        )
    }

    /// 傷・へこみと自由記録の主要入口ボタンです。
    private var quickActions: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button { start(.damage) } label: {
                Label("maintenance.entry.damage", systemImage: "exclamationmark.triangle")
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.destructiveRed)
            .accessibilityIdentifier("macos-maintenance-entry-damage")

            Button { start(.freeform) } label: {
                Label("maintenance.entry.freeform", systemImage: "square.and.pencil")
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
        }
    }

    /// 作業の入口の一覧です。
    private func shortcutSection(titleKey: String, shortcuts: [MaintenanceEntryShortcut]) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 150), alignment: .leading)],
                alignment: .leading,
                spacing: DesignSpacingTokens.sm
            ) {
                ForEach(shortcuts, id: \.id) { shortcut in
                    Button(LocalizedStringKey(shortcut.localizationKey)) { start(.shortcut(shortcut)) }
                        .buttonStyle(.bordered)
                }
            }
        }
    }

    /// 領域から部品と作業の型を選ぶ区画です。
    private var areaSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("maintenance.entry.by_area")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            MacOSMaintenancePartSelector(catalog: state.catalog) { partID, workType in
                start(.part(partID, workType))
            }
        }
    }

    /// 入口を選んで親へ選択結果を渡します。
    private func start(_ request: MaintenanceEntryRequest) {
        onSelect(request)
    }
}
#endif
