#if os(iOS)
import SwiftUI
import ZD8Domain

/// 次回目安(距離と月数)の入力行です。
struct IOSMaintenanceEditorNextDueRow: View {
    /// 次回目安を読み書きする Binding です。両方空なら nil です。
    @Binding var nextDue: MaintenanceInterval?

    /// 距離と月数の入力欄を横に並べます。
    ///
    /// 責務: 次回目安の2つの値を入力へ結びます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("maintenance.field.next_due")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack {
                TextField("maintenance.field.next_due_kilometers", value: kilometers, format: .number)
                    .keyboardType(.decimalPad)
                TextField("maintenance.field.next_due_months", value: months, format: .number)
                    .keyboardType(.numberPad)
            }
        }
    }

    /// 次回の距離(km)を読み書きする Binding です。
    private var kilometers: Binding<Double?> {
        Binding(
            get: { nextDue?.kilometers },
            set: { value in store { $0.kilometers = value } }
        )
    }

    /// 次回までの月数を読み書きする Binding です。
    private var months: Binding<Int?> {
        Binding(
            get: { nextDue?.months },
            set: { value in store { $0.months = value } }
        )
    }

    /// 次回目安を書き換えて保存します。両方空になれば nil にします。
    ///
    /// 責務: 目安の1つの値の変更を `nextDue` へ反映します。
    /// - Parameter change: 目安を書き換える処理。
    private func store(_ change: (inout MaintenanceInterval) -> Void) {
        var interval = nextDue ?? MaintenanceInterval()
        change(&interval)
        nextDue = MaintenanceIntervalEditing.interval(kilometers: interval.kilometers, months: interval.months)
    }
}
#endif
