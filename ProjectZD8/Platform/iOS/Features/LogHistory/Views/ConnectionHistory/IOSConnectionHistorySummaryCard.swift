#if os(iOS)
import SwiftUI

/// 接続履歴一覧の上部に配置する今月の走行サマリーカードです。
struct IOSConnectionHistorySummaryCard: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 集計対象の今月サマリー指標です。
    let metrics: ConnectionHistorySummaryMetrics

    /// 走行時間と走行距離を整形します。
    private var measurementFormatter: ConnectionHistoryMeasurementFormatter {
        .localized(locale)
    }

    /// 今月の走行回数・合計時間・合計距離を3列グリッドで描画します。
    ///
    /// 責務: 3つの主要指標を `.insetGrouped` 内の1行へ等幅配置し、距離未記録時は `0 km` に潰さず `-` と注記で表現します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: 0) {
                sessionCountColumn
                columnDivider
                durationColumn
                columnDivider
                distanceColumn
            }
            if metrics.hasMissingDistanceRecords && metrics.totalRecordedDistanceKilometers != nil {
                Text("history.summary.distance.partial_note")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityIdentifier("ios-history-summary-card")
    }

    /// 今月の走行回数列です。
    private var sessionCountColumn: some View {
        metricColumn(titleKey: "history.summary.monthly_sessions") {
            HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.xs) {
                Text(metrics.sessionCount, format: .number)
                    .designNumericFont(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("history.summary.unit_sessions")
                    .font(DesignTypographyTokens.caption.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 今月の合計走行時間列です。
    private var durationColumn: some View {
        metricColumn(titleKey: "history.summary.monthly_duration") {
            Text(measurementFormatter.durationText(metrics.totalDuration))
                .designNumericFont(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    /// 今月の合計走行距離列です。
    private var distanceColumn: some View {
        metricColumn(titleKey: "history.summary.monthly_distance") {
            Text(distanceDisplayText)
                .designNumericFont(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(
                    metrics.totalRecordedDistanceKilometers == nil
                        ? DesignColorTokens.textSecondary
                        : DesignColorTokens.textPrimary
                )
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .accessibilityLabel(distanceAccessibilityLabel)
        }
    }

    /// 合計距離の表示文字列です。未記録時は `"-"` を返します。
    private var distanceDisplayText: String {
        guard let kilometers = metrics.totalRecordedDistanceKilometers else { return "-" }
        return measurementFormatter.distanceText(kilometers)
    }

    /// 合計距離のアクセシビリティラベルです。
    private var distanceAccessibilityLabel: Text {
        if let kilometers = metrics.totalRecordedDistanceKilometers {
            return Text(measurementFormatter.distanceText(kilometers))
        }
        return Text("history.distance.unsupported")
    }

    /// 列間の縦区切り線です。
    private var columnDivider: some View {
        Divider()
            .frame(height: 34)
    }

    /// 見出しと値を縦に揃えた1列分の指標セルを構築します。
    ///
    /// 責務: 3列レイアウトの各列に共通の余白・整列・見出し書式を適用します。
    /// - Parameters:
    ///   - titleKey: 列上部の見出しローカライズキー。
    ///   - value: 数値・単位を含む値ビュー。
    /// - Returns: 均等幅を持つ1列分の指標ビュー。
    private func metricColumn<ValueContent: View>(
        titleKey: LocalizedStringKey,
        @ViewBuilder value: () -> ValueContent
    ) -> some View {
        VStack(spacing: DesignSpacingTokens.xs) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            value()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, DesignSpacingTokens.xs)
        .accessibilityElement(children: .combine)
    }
}
#endif
