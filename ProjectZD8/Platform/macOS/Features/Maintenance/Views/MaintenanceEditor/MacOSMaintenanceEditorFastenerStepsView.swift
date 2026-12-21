#if os(macOS)
import SwiftUI
import ZD8Domain

/// 部位の段階締め(トルク・角度)の指定の行と、足す・消すの操作です。
struct MacOSMaintenanceEditorFastenerStepsView: View {
    /// 編集する部位です。
    let group: MaintenanceFastenerGroup
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 段階の行と、足すボタンを並べます。
    ///
    /// 責務: 段階の数値の変更・削除・追加を、部位の変更として送ります。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("maintenance.fastener.steps")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            ForEach(Array(group.specifiedSteps.enumerated()), id: \.offset) { index, step in
                HStack {
                    Text(LocalizedStringKey(step.labelLocalizationKey))
                    TextField("", value: valueBinding(index, step), format: .number)
                        .multilineTextAlignment(.trailing)
                        .designNumericFont(DesignTypographyTokens.body)
                        .frame(width: MacOSMaintenanceMetrics.stepValueWidth)
                    Text(step.unitSymbol).foregroundStyle(DesignColorTokens.textSecondary)
                    Button { change(MaintenanceTighteningStepEditing.removing(from: group.specifiedSteps, at: index)) } label: {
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
        send(.fastenerGroupChanged(changed))
    }
}
#endif
