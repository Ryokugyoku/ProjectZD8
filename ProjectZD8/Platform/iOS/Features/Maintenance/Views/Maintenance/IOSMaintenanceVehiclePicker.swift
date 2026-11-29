#if os(iOS)
import SwiftUI

/// 整備の対象車両を選ぶカードです。
struct IOSMaintenanceVehiclePicker: View {
    /// 選べる登録車両です。
    let vehicles: [VehicleProfile]
    /// 選択中の車両 ID です。
    let selectedVehicleID: VehicleID?
    /// 車両を選んだ時の処理です。
    let onSelect: (VehicleID) -> Void

    /// 車両の選択欄、または車両がない時の案内を描画します。
    ///
    /// 責務: 登録車両の Picker か、未登録の案内を出します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.chipSpacing) {
            Text("maintenance.vehicle")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            if vehicles.isEmpty {
                Label("maintenance.vehicle.empty", systemImage: "car.badge.questionmark")
                    .foregroundStyle(.secondary)
            } else {
                Picker("maintenance.vehicle", selection: selection) {
                    ForEach(vehicles) { vehicle in
                        Text(vehicle.name.isEmpty ? vehicle.displayIdentifier : vehicle.name).tag(vehicle.id)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .padding(IOSMaintenanceMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.cardCornerRadius, style: .continuous))
    }

    /// 選択中の車両を型付き操作へ変換する Binding です。
    private var selection: Binding<VehicleID> {
        Binding(
            get: { selectedVehicleID ?? vehicles.first?.id ?? VehicleID() },
            set: onSelect
        )
    }
}
#endif
