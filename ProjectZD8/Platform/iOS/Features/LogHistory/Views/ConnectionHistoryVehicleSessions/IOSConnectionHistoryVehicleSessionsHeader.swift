#if os(iOS)
import SwiftUI

/// 車両別一覧の上部で、総件数、総時間、総走行距離、中断件数を示す概要です。
struct IOSConnectionHistoryVehicleSessionsHeader: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 表示する車両別履歴集計です。見つからない時は `nil` で、何も描画しません。
    let group: ConnectionHistoryVehicleGroup?

    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 3列サマリーと任意の中断注意バッジを描画します。
    ///
    /// 責務: 1件の車両グループを等幅数字の件数・総時間・総走行距離と警告表示へ配置します。
    var body: some View {
        if let group {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                HStack(spacing: 0) {
                    metricColumn(
                        value: group.sessionCount.formatted(.number.locale(locale)),
                        titleKey: "history.summary.total",
                        color: DesignColorTokens.textPrimary
                    )
                    Divider().frame(height: 34)
                    metricColumn(
                        value: measurementFormatter.durationText(group.totalDuration),
                        titleKey: "history.summary.duration",
                        color: DesignColorTokens.textPrimary
                    )
                    Divider().frame(height: 34)
                    metricColumn(
                        value: distanceDisplayText(for: group),
                        titleKey: "history.summary.distance",
                        color: group.totalDistanceKilometers == nil
                            ? DesignColorTokens.textSecondary
                            : DesignColorTokens.textPrimary
                    )
                }
                if group.interruptedCount > 0 {
                    IOSConnectionHistoryWarningBadge(count: group.interruptedCount)
                }
            }
            .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// 車両グループの距離表示文字列を返します。全件揃わない場合は `"-"` を返します。
    ///
    /// 責務: 未確定の総走行距離を `0 km` に潰さず `"-"` で表します。
    /// - Parameter group: 表示対象の車両グループ。
    /// - Returns: 単位付き距離文字列または `"-"`。
    private func distanceDisplayText(for group: ConnectionHistoryVehicleGroup) -> String {
        guard let totalDistance = group.totalDistanceKilometers else { return "-" }
        return measurementFormatter.distanceText(totalDistance)
    }

    /// 1列分の見出しと等幅数値を縦に並べます。
    ///
    /// 責務: 概要グリッドの各セルに統一の余白とフォントを適用します。
    /// - Parameters:
    ///   - value: 表示する集計値文字列。
    ///   - titleKey: 集計項目のローカライズキー。
    ///   - color: 値の表示色。
    /// - Returns: 1列分の集計セルビュー。
    private func metricColumn(value: String, titleKey: LocalizedStringKey, color: Color) -> some View {
        VStack(spacing: DesignSpacingTokens.xs) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DesignSpacingTokens.xs)
        .accessibilityElement(children: .combine)
    }
}
#endif
