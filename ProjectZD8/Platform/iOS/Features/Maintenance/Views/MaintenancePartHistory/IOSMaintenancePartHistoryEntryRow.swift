#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部品別履歴の1件分の行です。日付・走行距離・作業の型・入力した項目の値を出します。
struct IOSMaintenancePartHistoryEntryRow: View {
    /// 表示する履歴です。
    let entry: MaintenancePartHistoryEntry
    /// 履歴の部品です。
    let partID: MaintenanceCatalogPartID?
    /// 項目の表示名を引くカタログです。
    let catalog: MaintenanceCatalog

    /// 見出しの1行と、項目の値の一覧を縦に並べます。
    ///
    /// 責務: 履歴1件を、`MaintenanceFieldValueSummary` の値つきの行にします。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack {
                Text(entry.performedAt, format: .dateTime.year().month().day())
                    .designNumericFont(DesignTypographyTokens.cardTitle)
                Spacer()
                if let kilometers = entry.odometerKilometers {
                    Text(Measurement(value: kilometers, unit: UnitLength.kilometers), format: .measurement(
                        width: .abbreviated,
                        usage: .asProvided,
                        numberFormatStyle: .number.precision(.fractionLength(0))
                    ))
                    .designNumericFont(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Text(LocalizedStringKey(entry.workType.localizationKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.accentCyan)
            ForEach(summary, id: \.fieldID) { field in
                LabeledContent(LocalizedStringKey(field.fieldLocalizationKey)) {
                    IOSMaintenanceFieldValueText(entry: field)
                }
                .font(.caption)
            }
        }
        .padding(.vertical, 4)
    }

    /// 履歴の値を、項目の並びに沿った要約へ直したものです。
    private var summary: [MaintenanceFieldValueSummaryEntry] {
        MaintenanceFieldValueSummary.entries(
            partID: partID,
            workType: entry.workType,
            fieldValues: entry.fieldValues,
            catalog: catalog
        )
    }
}
#endif
