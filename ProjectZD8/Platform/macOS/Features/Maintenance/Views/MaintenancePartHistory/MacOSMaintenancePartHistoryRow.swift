#if os(macOS)
import SwiftUI
import ZD8Domain

/// 部品別履歴の 1 行です。日付、走行距離、作業の型、入力した値を出します。
struct MacOSMaintenancePartHistoryRow: View {
    /// 表示する履歴です。
    let entry: MaintenancePartHistoryEntry
    /// 履歴の部品です。
    let partID: MaintenanceCatalogPartID
    /// 項目名を引くカタログです。
    let catalog: MaintenanceCatalog

    /// 日付・距離・作業の型の見出しと、値の一覧を並べます。
    ///
    /// 責務: 1 件の履歴を `DesignSurfaceStyle.contentCard` として描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack {
                Text(entry.performedAt, format: .dateTime.year().month().day())
                    .designNumericFont(DesignTypographyTokens.cardTitle)
                Spacer()
                if let odometer = entry.odometerKilometers {
                    MacOSMaintenanceDistanceText(kilometers: odometer)
                        .designNumericFont(DesignTypographyTokens.callout)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Text(LocalizedStringKey(entry.workType.localizationKey))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.accentCyan)
            ForEach(summary, id: \.fieldID) { field in
                MacOSMaintenancePartHistoryValue(entry: field)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }

    /// 履歴の値を、カタログの並びの要約へ変えたものです。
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
