#if os(macOS)
import SwiftUI

/// 記録を選んでいない時に右ペインへ出す案内です。
struct MacOSMaintenanceOverview: View {
    /// 最後に同期した日時です。
    let lastSynchronizedAt: Date?
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 案内の文言と同期日時を並べます。
    ///
    /// 責務: 「記録を選ぶか、記録する」の案内を描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: 20 * metrics.scale) {
            Spacer()
            Image(systemName: "wrench.and.screwdriver.fill")
                .font(.system(size: metrics.overviewSymbolSize, weight: .medium))
                .foregroundStyle(.tint)
            Text("maintenance.overview.title")
                .font(.system(size: metrics.overviewTitleFontSize, weight: .bold, design: .rounded))
            Text("maintenance.overview.message")
                .font(.title3).foregroundStyle(.secondary)
                .frame(maxWidth: metrics.overviewTextMaxWidth, alignment: .leading)
            if let lastSynchronizedAt {
                Label {
                    Text(lastSynchronizedAt, format: .dateTime.year().month().day().hour().minute())
                } icon: { Image(systemName: "checkmark.icloud.fill") }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(metrics.overviewPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
#endif
