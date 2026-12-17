#if os(iOS)
import SwiftUI

/// iPhone の車両編集フォームで年式・タンク容量・メモを入力します。
struct IOSVehicleEditorSpecificationsSection: View {
    /// 年式のバインディングです。
    @Binding var modelYear: Int?
    /// タンク容量（L）のバインディングです。
    @Binding var tankCapacityLiters: Double?
    /// 任意メモのバインディングです。
    @Binding var note: String

    /// 年式・タンク容量・メモの標準入力行を描画します。
    ///
    /// 責務: 数値フォーマット付きの諸元欄と複数行メモ欄を `.insetGrouped` 形式で提供します。
    var body: some View {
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
