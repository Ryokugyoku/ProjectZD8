#if os(macOS)
import SwiftUI
import ZD8Domain

/// 明細の次回目安(距離・月数)の入力行です。
struct MacOSMaintenanceEditorNextDueRow: View {
    /// 編集する明細です。
    let item: MaintenanceWorkItem
    /// 明細の変更を通知する処理です。
    let onChange: (MaintenanceWorkItem) -> Void

    /// ラベルと、距離・月数の欄を並べます。
    ///
    /// 責務: 距離と月数の入力を明細の次回目安へ書き戻します。
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            Text("maintenance.field.next_due").frame(width: MacOSMaintenanceMetrics.fieldLabelWidth, alignment: .leading)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack {
                    TextField("", value: kilometers, format: .number)
                        .labelsHidden()
                        .designNumericFont(DesignTypographyTokens.body)
                        .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
                    Text("maintenance.field.next_due_kilometers")
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                HStack {
                    TextField("", value: months, format: .number)
                        .labelsHidden()
                        .designNumericFont(DesignTypographyTokens.body)
                        .frame(width: MacOSMaintenanceMetrics.numberFieldWidth)
                    Text("maintenance.field.next_due_months")
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// 次回までの距離の欄です。
    private var kilometers: Binding<Double?> {
        Binding(get: { item.nextDue?.kilometers }, set: { value in
            write(MaintenanceIntervalEditing.interval(kilometers: value, months: item.nextDue?.months))
        })
    }

    /// 次回までの月数の欄です。
    private var months: Binding<Int?> {
        Binding(get: { item.nextDue?.months }, set: { value in
            write(MaintenanceIntervalEditing.interval(kilometers: item.nextDue?.kilometers, months: value))
        })
    }

    /// 次回目安を明細へ書き戻します。距離も月数も空なら nil で目安そのものを外します。
    private func write(_ interval: MaintenanceInterval?) {
        var changed = item
        changed.nextDue = interval
        onChange(changed)
    }
}
#endif
