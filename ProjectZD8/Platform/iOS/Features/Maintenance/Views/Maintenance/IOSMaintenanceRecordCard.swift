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
                Image(systemName: iconName)
                    .font(.title3)
                    .foregroundStyle(iconColor)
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

    /// 左のアイコンです。傷の記録は警告のアイコンにします。
    private var iconName: String {
        record.isDamageReport ? "exclamationmark.triangle.fill" : "wrench.and.screwdriver.fill"
    }

    /// 左のアイコンの色です。傷の記録は修理状態の色、整備記録はシアンにします。
    private var iconColor: Color {
        record.damage?.status.iosColor ?? Color.cyan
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
            if let status = record.damage?.status {
                Label(LocalizedStringKey(status.localizationKey), systemImage: "circle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(status.iosColor)
            }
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
