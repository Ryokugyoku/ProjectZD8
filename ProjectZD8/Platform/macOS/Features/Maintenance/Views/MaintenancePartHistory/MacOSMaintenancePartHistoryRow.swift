#if os(macOS)
import SwiftUI

/// 部品別履歴の1行です。日付、走行距離、作業の型、入力した値を出します。
struct MacOSMaintenancePartHistoryRow: View {
    /// 表示する履歴です。
    let entry: MaintenancePartHistoryEntry
    /// 履歴の部品です。
    let partID: MaintenanceCatalogPartID
    /// 項目名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 日付・距離・作業の型の見出しと、値の一覧を並べます。
    ///
    /// 責務: 1件の履歴をカードとして描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.performedAt, format: .dateTime.year().month().day()).font(.headline)
                Spacer()
                if let odometer = entry.odometerKilometers {
                    MacOSMaintenanceDistanceText(kilometers: odometer).font(.callout).foregroundStyle(.secondary)
                }
            }
            Text(LocalizedStringKey(entry.workType.localizationKey)).font(.subheadline).foregroundStyle(.tint)
            ForEach(summary, id: \.fieldID) { field in
                MacOSMaintenancePartHistoryValue(entry: field, metrics: metrics)
            }
        }
        .padding(metrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: metrics.cardCornerRadius, style: .continuous))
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
