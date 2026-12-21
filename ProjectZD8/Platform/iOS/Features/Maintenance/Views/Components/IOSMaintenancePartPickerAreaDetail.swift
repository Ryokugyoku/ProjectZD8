#if os(iOS)
import SwiftUI
import ZD8Domain

/// 選んだ領域の部位ごとに部品を並べます。
struct IOSMaintenancePartPickerAreaDetail: View {
    /// 表示する領域です。
    let area: MaintenanceCatalogArea

    /// 部位を見出しにして部品の一覧を描画します。
    ///
    /// 責務: 部位ごとの部品を、作業の型の選択への遷移つきで並べます。
    var body: some View {
        List {
            ForEach(area.sections, id: \.id) { section in
                Section(LocalizedStringKey(section.localizationKey)) {
                    ForEach(section.parts, id: \.id) { part in
                        NavigationLink(value: IOSMaintenancePartPickerDestination.part(part.id)) {
                            Text(LocalizedStringKey(part.localizationKey))
                        }
                    }
                }
            }
        }
        .navigationTitle(LocalizedStringKey(area.localizationKey))
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
