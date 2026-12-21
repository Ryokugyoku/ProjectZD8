#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部位の段階締め(トルク・角度)の指定の行と、足す・消すの操作です。
struct IOSMaintenanceEditorFastenerStepsView: View {
    /// 入力中の部位です。
    let group: MaintenanceFastenerGroup
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 段階の行と、足すボタンを並べます。
    ///
    /// 責務: 段階の数値の変更・削除・追加を、部位の変更として送ります。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("maintenance.fastener.steps").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ForEach(Array(group.specifiedSteps.enumerated()), id: \.offset) { index, step in
                HStack {
                    Text(LocalizedStringKey(step.labelLocalizationKey))
                    Spacer()
                    TextField("", value: valueBinding(index, step), format: .number)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: IOSMaintenanceMetrics.stepValueWidth)
                    Text(step.unitSymbol).foregroundStyle(.secondary)
                    Button(role: .destructive) { change(MaintenanceTighteningStepEditing.removing(from: group.specifiedSteps, at: index)) } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                Button("maintenance.fastener.add_torque_step", systemImage: "plus") {
                    change(MaintenanceTighteningStepEditing.addingTorque(to: group.specifiedSteps))
                }
                Button("maintenance.fastener.add_angle_step", systemImage: "plus") {
                    change(MaintenanceTighteningStepEditing.addingAngle(to: group.specifiedSteps))
                }
            }
            .buttonStyle(.borderless)
        }
    }

    /// 1段階の数値を読み書きする Binding です。
    private func valueBinding(_ index: Int, _ step: MaintenanceTighteningStep) -> Binding<Double> {
        Binding(
            get: { step.value },
            set: { change(MaintenanceTighteningStepEditing.updating(group.specifiedSteps, at: index, value: $0)) }
        )
    }

    /// 段階の並びを変えた部位を送ります。
    private func change(_ steps: [MaintenanceTighteningStep]) {
        var changed = group
        changed.specifiedSteps = steps
        editing.send(.fastenerGroupChanged(changed))
    }
}
#endif
