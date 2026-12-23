#if os(iOS)
import SwiftUI

/// iPhone の車両編集フォームで年式・タンク容量・法定検査期限・メモを入力します。
struct IOSVehicleEditorSpecificationsSection: View {
    /// 年式のバインディングです。
    @Binding var modelYear: Int?
    /// タンク容量（L）のバインディングです。
    @Binding var tankCapacityLiters: Double?
    /// 法定検査期限の設定有無バインディングです。
    @Binding var hasInspectionDueDate: Bool
    /// ピッカー表示用の法定検査満了日バインディングです。
    @Binding var inspectionPickerDate: Date
    /// 任意メモのバインディングです。
    @Binding var note: String
    /// 国別法定検査名称の解決に追従する環境のロケールです。
    @Environment(\.locale) private var locale

    /// 年式・タンク容量・法定検査期限・メモの標準入力行を描画します。
    ///
    /// 責務: 数値フォーマット付きの諸元欄、国別検査期限ピッカー、複数行メモ欄を `.insetGrouped` 形式で提供します。
    var body: some View {
        let inspectionLabelKey = VehicleInspectionDeadlineStatus.inspectionLabelKey(for: locale)
        Section("garage.section.other") {
            HStack(spacing: DesignSpacingTokens.md) {
                Text("garage.field.model_year")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                TextField("garage.field.model_year", value: $modelYear, format: .number.grouping(.never))
                    .keyboardType(.numberPad)
                    .designNumericFont()
                    .multilineTextAlignment(.trailing)
            }
            HStack(spacing: DesignSpacingTokens.md) {
                Text("garage.field.tank")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                TextField(
                    "garage.field.tank",
                    value: $tankCapacityLiters,
                    format: .number.precision(.fractionLength(0...1))
                )
                .keyboardType(.decimalPad)
                .designNumericFont()
                .multilineTextAlignment(.trailing)
            }
            Toggle(isOn: $hasInspectionDueDate) {
                Text(LocalizedStringKey(inspectionLabelKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-vehicle-editor-inspection-toggle")
            if hasInspectionDueDate {
                DatePicker(
                    selection: $inspectionPickerDate,
                    displayedComponents: .date
                ) {
                    Text("garage.field.inspection_due_date")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .accessibilityIdentifier("ios-vehicle-editor-inspection-picker")
            }
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("garage.field.note")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                TextField("garage.field.note", text: $note, axis: .vertical)
                    .lineLimit(3...7)
            }
        }
    }
}
#endif
