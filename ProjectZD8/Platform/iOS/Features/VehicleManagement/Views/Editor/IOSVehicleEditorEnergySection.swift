#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の車両編集フォームで動力分類とエネルギー種別を選択します。
struct IOSVehicleEditorEnergySection: View {
    /// 動力区分のバインディングです。
    let powertrain: Binding<VehiclePowertrainKind>
    /// エネルギー種別のバインディングです。
    let energySource: Binding<VehicleEnergySource>
    /// 現在選択中の動力区分で利用可能なエネルギー種別一覧です。
    let availableEnergySources: [VehicleEnergySource]

    /// 動力区分とエネルギー種別の標準ピッカーを描画します。
    ///
    /// 責務: `VehiclePowertrainKind` と利用可能な `VehicleEnergySource` の整合選択を提供します。
    var body: some View {
        Section("garage.section.energy") {
            Picker("garage.field.powertrain", selection: powertrain) {
                ForEach(VehiclePowertrainKind.allCases, id: \.self) { kind in
                    Text(LocalizedStringKey(GaragePresentationContent.powertrainLabelKey(for: kind)))
                        .tag(kind)
                }
            }
            Picker("garage.field.energy", selection: energySource) {
                ForEach(availableEnergySources, id: \.self) { source in
                    Text(LocalizedStringKey(GaragePresentationContent.energyLabelKey(for: source)))
                        .tag(source)
                }
            }
        }
    }
}
#endif
