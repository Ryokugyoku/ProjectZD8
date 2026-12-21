#if os(macOS)
import SwiftUI

/// 車両別履歴ヘッダーの集計表示です。
struct MacOSConnectionHistoryVehicleSessionsSummary: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する車両別履歴集計です。見つからない場合はゼロ値を使用します。
    let group: ConnectionHistoryVehicleGroup?

    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// セッション数、総時間、総走行距離、中断件数を並べます。
    ///
    /// 責務: 1 件の車両グループを車両別履歴ヘッダー用の集計列へ配置します。
    var body: some View {
        let totalDistance = group?.totalDistanceKilometers
        HStack(spacing: DesignSpacingTokens.lg) {
            MacOSConnectionHistoryMetric(
                value: (group?.sessionCount ?? 0).formatted(.number.locale(locale)),
                titleKey: "history.vehicle.sessions"
            )
            MacOSConnectionHistoryMetric(
                value: measurementFormatter.durationText(group?.totalDuration ?? 0),
                titleKey: "history.summary.duration"
            )
            MacOSConnectionHistoryMetric(
                value: totalDistance.map { measurementFormatter.distanceText($0) }
                    ?? measurementFormatter.unrecordedDistanceText(),
                titleKey: "history.summary.distance",
                valueColor: totalDistance == nil
                    ? DesignColorTokens.textSecondary
                    : DesignColorTokens.textPrimary
            )
            if let count = group?.interruptedCount, count > 0 {
                MacOSConnectionHistoryWarningBadge(count: count)
            }
        }
    }
}
#endif
