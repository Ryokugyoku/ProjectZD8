#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の PID 設定シート左側で 5 系統カテゴリを選択するサイドバーです。
struct MacOSVehiclePIDSettingsSidebar: View {
    /// 5 系統全カテゴリの表示項目一覧です。
    let items: [MacOSVehiclePIDSettingsState.SidebarItem]
    /// 現在選択中のカテゴリです。
    @Binding var selectedCategory: VehiclePIDSettingsCategory

    /// 5 系統カテゴリボタンの一覧を縦方向に描画します。
    ///
    /// 責務: 系統ごとのアイコン・名称・一致件数を表示し、選択中系統をシアンで強調します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("garage.pid_settings.sidebar.title")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(.horizontal, DesignSpacingTokens.sm)
                    .padding(.bottom, DesignSpacingTokens.xs)

                ForEach(items) { item in
                    sidebarRow(item)
                }
            }
            .padding(DesignSpacingTokens.md)
        }
        .frame(width: MacOSVehicleManagementMetrics.pidSettingsSidebarWidth)
        .background(DesignColorTokens.backgroundGrouped)
    }

    /// 1 系統分のサイドバー選択ボタンです。
    ///
    /// 責務: カテゴリアイコン・名称・一致エントリ数と選択中ハイライトを描画します。
    private func sidebarRow(_ item: MacOSVehiclePIDSettingsState.SidebarItem) -> some View {
        let isSelected = item.id == selectedCategory
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return Button {
            selectedCategory = item.id
        } label: {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: VehiclePIDSettingsPresentation.categorySymbol(for: item.id))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                    .frame(width: 20)
                Text(LocalizedStringKey(item.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Text("\(item.entryCount)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            }
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : Color.clear,
                in: shape
            )
            .overlay {
                if isSelected {
                    shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.55), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("macos-pid-category-\(item.id.id)")
    }
}
#endif
