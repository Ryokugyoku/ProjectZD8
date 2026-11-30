#if os(iOS)
import SwiftUI

/// 記録を領域で絞り込むチップの列です。
struct IOSMaintenanceAreaFilterBar: View {
    /// 絞り込みに使える領域です。
    let areas: [MaintenanceCatalogArea]
    /// 選択中の領域 ID です。nil なら絞り込みません。
    let selectedAreaID: String?
    /// 領域を選んだ時の処理です。nil で解除します。
    let onSelect: (String?) -> Void

    /// 「すべての領域」と各領域のチップを横に並べます。
    ///
    /// 責務: 領域の選択状態を見せ、選択を送ります。
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: IOSMaintenanceMetrics.chipSpacing) {
                chip(titleKey: "maintenance.filter.area.all", areaID: nil)
                ForEach(areas, id: \.id) { area in
                    chip(titleKey: area.localizationKey, areaID: area.id)
                }
            }
        }
        .accessibilityLabel(Text("maintenance.filter"))
    }

    /// 1つの領域のチップです。
    ///
    /// 責務: 選択中かどうかでスタイルを変えたボタンを作ります。
    /// - Parameters:
    ///   - titleKey: 表示名のローカライズキー。
    ///   - areaID: 領域 ID。nil は「すべて」。
    /// - Returns: チップのボタン。
    @ViewBuilder
    private func chip(titleKey: String, areaID: String?) -> some View {
        if selectedAreaID == areaID {
            Button(LocalizedStringKey(titleKey)) { onSelect(areaID) }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
        } else {
            Button(LocalizedStringKey(titleKey)) { onSelect(areaID) }
                .buttonStyle(.bordered)
        }
    }
}
#endif
