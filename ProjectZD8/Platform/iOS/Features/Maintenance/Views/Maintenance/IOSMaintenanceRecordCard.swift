#if os(iOS)
import SwiftUI

/// 整備記録1件の要約カードです。押すと編集を開始します。
struct IOSMaintenanceRecordCard: View {
    /// 表示する整備記録です。
    let record: MaintenanceRecord
    /// 部品の表示名キーを引くカタログです。
    let catalog: MaintenanceCatalog
    /// カードを押した時の処理です。
    let onSelect: () -> Void

    /// アイコン、見出し、日付・距離・費用・写真枚数を並べます。
    ///
    /// 責務: 記録1件を1枚のカードにします。
    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: IOSMaintenanceMetrics.recordRowSpacing) {
                Image(systemName: "wrench.and.screwdriver.fill")
                    .font(.title3)
                    .foregroundStyle(Color.cyan)
                    .frame(width: IOSMaintenanceMetrics.recordIconSize, height: IOSMaintenanceMetrics.recordIconSize)
                    .background(
                        Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.recordIconCornerRadius)
                    )
                details
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(IOSMaintenanceMetrics.cardPadding)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: IOSMaintenanceMetrics.cardCornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("ios-maintenance-record-\(record.id.rawValue.uuidString)")
    }

    /// 見出しと、日付・距離・費用・写真枚数・作業中の印です。
    private var details: some View {
        VStack(alignment: .leading, spacing: IOSMaintenanceMetrics.cardSpacing) {
            IOSMaintenanceRecordHeadlineText(record: record, catalog: catalog)
                .font(.headline)
                .foregroundStyle(.primary)
            Text(record.performedAt, format: .dateTime.year().month().day())
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: IOSMaintenanceMetrics.chipSpacing) {
                if let kilometers = record.odometerKilometers {
                    Text(Measurement(value: kilometers, unit: UnitLength.kilometers), format: .measurement(
                        width: .abbreviated,
                        usage: .asProvided,
                        numberFormatStyle: .number.precision(.fractionLength(0))
                    ))
                }
                if let cost = record.totalCost {
                    Text(cost, format: .currency(code: Locale.current.currency?.identifier ?? "JPY"))
                }
                if !record.photos.isEmpty {
                    Label("\(record.photos.count)", systemImage: "photo")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if MaintenanceRecordEditing.isInProgress(record.status) {
                Text("maintenance.status.in_progress")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.cyan)
            }
        }
    }
}
#endif
