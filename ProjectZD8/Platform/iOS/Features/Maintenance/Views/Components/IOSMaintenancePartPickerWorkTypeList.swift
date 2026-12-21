#if os(iOS)
import SwiftUI
import ZD8Domain

/// 選んだ部品に使える作業の型を並べ、選ぶと確定します。
struct IOSMaintenancePartPickerWorkTypeList: View {
    /// 選んだ部品です。
    let part: MaintenanceCatalogPart
    /// 部品と作業の型が決まった時の処理です。
    let onSelect: (MaintenanceCatalogPartID, MaintenanceWorkType) -> Void

    /// 作業の型の一覧を描画します。
    ///
    /// 責務: 部品が対応する作業の型ごとに、選択を送るボタンを並べます。
    var body: some View {
        List(part.workTypes, id: \.self) { workType in
            Button(LocalizedStringKey(workType.localizationKey)) {
                onSelect(part.id, workType)
            }
            .foregroundStyle(.primary)
        }
        .navigationTitle(LocalizedStringKey(part.localizationKey))
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
