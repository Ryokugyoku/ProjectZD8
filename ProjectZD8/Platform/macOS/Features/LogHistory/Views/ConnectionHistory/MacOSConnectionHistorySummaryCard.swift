#if os(macOS)
import SwiftUI

/// 左ペイン上部に表示する今月の接続履歴サマリーカードです。
struct MacOSConnectionHistorySummaryCard: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 今月分の集計結果です。
    let summary: ConnectionHistorySummaryMetrics
    /// 走行時間と走行距離の整形器です。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 今月の走行回数、合計時間、記録済み距離、要確認件数を描画します。
    ///
    /// 責務: `nil` の走行距離を `0 km` に丸めず未記録表示とし、等幅数字で今月の履歴概要を示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text("history.summary.month.title")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: DesignSpacingTokens.xs)
                if summary.attentionCount > 0 {
                    MacOSConnectionHistoryWarningBadge(count: summary.attentionCount)
                }
            }
            HStack(spacing: DesignSpacingTokens.md) {
                metricCell(
                    value: summary.sessionCount.formatted(.number.locale(locale)),
                    titleKey: "history.summary.total",
                    color: DesignColorTokens.textPrimary
                )
                metricCell(
                    value: measurementFormatter.durationText(summary.totalDuration),
                    titleKey: "history.summary.duration",
                    color: DesignColorTokens.textPrimary
                )
                metricCell(
                    value: distanceDisplayText,
                    titleKey: "history.summary.distance",
                    color: summary.totalRecordedDistanceKilometers == nil
                        ? DesignColorTokens.textSecondary
                        : DesignColorTokens.textPrimary
                )
            }
            if summary.hasMissingDistanceRecords && summary.totalRecordedDistanceKilometers != nil {
                Text("history.summary.distance.partial_note")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-monthly-summary")
    }

    /// 記録済み距離がある場合は単位付き文字列を、全件未記録時は未記録文言を返します。
    private var distanceDisplayText: String {
        guard let totalDistance = summary.totalRecordedDistanceKilometers else {
            return measurementFormatter.unrecordedDistanceText()
        }
        return measurementFormatter.distanceText(totalDistance)
    }

    /// サマリー内の 1 指標セルを描画します。
    ///
    /// 責務: 指標の値とローカライズ済み見出しを等幅数値フォントで縦並びに描画します。
    private func metricCell(value: String, titleKey: LocalizedStringKey, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
