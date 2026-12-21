#if os(iOS)
import SwiftUI
import ZD8Domain

/// 記録を領域で絞り込む Capsule チップの横スクロールバーです。
struct IOSMaintenanceAreaFilterBar: View {
    /// 絞り込みに使える領域です。
    let areas: [MaintenanceCatalogArea]
    /// 選択中の領域 ID です。nil なら絞り込みません。
    let selectedAreaID: String?
    /// 領域を選んだ時の処理です。nil で解除します。
    let onSelect: (String?) -> Void

    /// 「すべての領域」と各領域のチップを横に並べます。
    ///
    /// 責務: 領域の選択状態を見せ、選択を通知します。
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignSpacingTokens.sm) {
                chip(titleKey: "maintenance.filter.area.all", areaID: nil)
                ForEach(areas, id: \.id) { area in
                    chip(titleKey: area.localizationKey, areaID: area.id)
                }
            }
            .padding(.vertical, 2)
        }
        .accessibilityLabel(Text("maintenance.filter"))
    }

    /// 1 つの領域のチップです。
    ///
    /// 責務: 選択中かどうかでシアン塗りと背景カードを切り替えます。
    private func chip(titleKey: String, areaID: String?) -> some View {
        let isSelected = selectedAreaID == areaID
        let shape = Capsule(style: DesignRadiusTokens.cornerStyle)
        return Button {
            onSelect(areaID)
        } label: {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.footnote.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.white : DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.md)
                .padding(.vertical, DesignSpacingTokens.sm)
                .background(
                    isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.backgroundElevated,
                    in: shape
                )
                .overlay {
                    if !isSelected {
                        shape.strokeBorder(DesignColorTokens.separator, lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
    }
}
#endif
