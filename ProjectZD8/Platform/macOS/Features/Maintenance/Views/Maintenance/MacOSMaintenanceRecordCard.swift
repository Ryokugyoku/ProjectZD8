#if os(macOS)
import SwiftUI

/// 整備記録1件の要約カードです。押すと編集を始めます。
struct MacOSMaintenanceRecordCard: View {
    /// 表示する記録です。
    let record: MaintenanceRecord
    /// 見出しに使うカタログです。
    let catalog: MaintenanceCatalog
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// カードが押された時の処理です。
    let onSelect: () -> Void

    /// 見出し・日付・走行距離・費用・写真枚数を並べます。
    ///
    /// 責務: 1件の記録を押せるカードとして描画します。
    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    if let damage = record.damage {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(damage.status.macOSColor)
                    }
                    MacOSMaintenanceRecordHeadlineText(record: record, catalog: catalog)
                        .font(.headline).lineLimit(1)
                    Spacer()
                    if MaintenanceRecordEditing.isInProgress(record.status) {
                        Label("maintenance.status.in_progress", systemImage: "hammer.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
                Text(record.performedAt, format: .dateTime.year().month().day())
                    .font(.caption).foregroundStyle(.secondary)
                if let status = record.damage?.status {
                    Label(LocalizedStringKey(status.localizationKey), systemImage: "circle.fill")
                        .font(.caption2.weight(.semibold)).foregroundStyle(status.macOSColor)
                }
                details
            }
            .padding(metrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: metrics.cardCornerRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-maintenance-record-\(record.id.rawValue.uuidString)")
    }

    /// 走行距離・費用・写真枚数の行です。
    private var details: some View {
        HStack(spacing: 10) {
            if let odometer = record.odometerKilometers {
                Label { MacOSMaintenanceDistanceText(kilometers: odometer) } icon: { Image(systemName: "gauge.with.dots.needle.33percent") }
            }
            if let cost = record.totalCost {
                Label { MacOSMaintenanceCostText(cost: cost) } icon: { Image(systemName: "yensign.circle") }
            }
            if !record.photos.isEmpty {
                Label("\(record.photos.count)", systemImage: "photo")
            }
        }
        .font(.caption2).foregroundStyle(.secondary)
    }
}
#endif
