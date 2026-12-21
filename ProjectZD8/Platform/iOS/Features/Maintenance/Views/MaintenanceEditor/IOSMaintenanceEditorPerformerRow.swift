#if os(iOS)
import SwiftUI
import ZD8Domain

/// 実施者(自分/店)の選択と、店名の入力です。
struct IOSMaintenanceEditorPerformerRow: View {
    /// 実施者を読み書きする Binding です。
    @Binding var performer: MaintenancePerformer

    /// 自分/店の切り替えと、店の時だけ店名の欄を描画します。
    ///
    /// 責務: 実施者の種類と店名を入力へ結びます。
    var body: some View {
        Picker("maintenance.field.performer", selection: isShop) {
            Text("maintenance.performer.self").tag(false)
            Text("maintenance.performer.shop").tag(true)
        }
        .pickerStyle(.segmented)
        if MaintenanceRecordEditing.isShop(performer) {
            TextField("maintenance.field.shop_name", text: shopName)
        }
    }

    /// 実施者が店かを読み書きする Binding です。
    private var isShop: Binding<Bool> {
        Binding(
            get: { MaintenanceRecordEditing.isShop(performer) },
            set: { performer = MaintenanceRecordEditing.performer(isShop: $0, shopName: shopName.wrappedValue) }
        )
    }

    /// 店名を読み書きする Binding です。
    private var shopName: Binding<String> {
        Binding(
            get: { MaintenanceRecordEditing.shopName(performer) },
            set: { performer = MaintenanceRecordEditing.performer(isShop: true, shopName: $0) }
        )
    }
}
#endif
