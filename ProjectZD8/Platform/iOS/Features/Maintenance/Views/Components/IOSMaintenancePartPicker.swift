#if os(iOS)
import SwiftUI
import ZD8Domain

/// 領域、部位、部品、作業の型の順にたどって、部品と作業の型を選びます。
///
/// `NavigationStack` の中に置いて使います。
struct IOSMaintenancePartPicker: View {
    /// 部品と作業の型の定義です。
    let catalog: MaintenanceCatalog
    /// 部品と作業の型が決まった時の処理です。
    let onSelect: (MaintenanceCatalogPartID, MaintenanceWorkType) -> Void

    /// 領域の一覧と、その先の遷移先を描画します。
    ///
    /// 責務: 領域を並べ、領域・部品への遷移先を登録します。
    var body: some View {
        List(catalog.areas, id: \.id) { area in
            NavigationLink(value: IOSMaintenancePartPickerDestination.area(area.id)) {
                Text(LocalizedStringKey(area.localizationKey))
            }
        }
        .navigationTitle("maintenance.picker.title")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: IOSMaintenancePartPickerDestination.self) { destination in
            switch destination {
            case let .area(areaID):
                if let area = catalog.areas.first(where: { $0.id == areaID }) {
                    IOSMaintenancePartPickerAreaDetail(area: area)
                }
            case let .part(partID):
                if let part = catalog.part(for: partID) {
                    IOSMaintenancePartPickerWorkTypeList(part: part, onSelect: onSelect)
                }
            }
        }
    }
}
#endif
