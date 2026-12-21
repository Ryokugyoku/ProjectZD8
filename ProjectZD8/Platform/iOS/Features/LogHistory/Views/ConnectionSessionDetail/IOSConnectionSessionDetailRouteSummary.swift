#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション詳細で、走行ルートの長さ・記録できた時間・記録できた割合を横に並べて表示します。
struct IOSConnectionSessionDetailRouteSummary: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 整形済みの要約の文字列です。
    let summary: DrivingRouteSummaryText
    /// 環境ロケールへ動的に再整形するための生の要約値です。
    var rawSummary: DrivingRouteSummary?

    /// 要約の3項目を等幅で並べます。
    ///
    /// 責務: 整形済みの文字列を等幅数字でそれぞれの見出しと組にして描画します。
    var body: some View {
        let displaySummary = rawSummary.map { DrivingRouteSummaryFormatter.localized(locale).text(for: $0) } ?? summary
        HStack(alignment: .top, spacing: IOSDrivingRouteDetailMetrics.summarySpacing) {
            item(value: displaySummary.lengthText, titleKey: "history.route.summary.length.gps")
            item(value: displaySummary.recordedDurationText, titleKey: "history.route.summary.recorded_duration")
            item(value: displaySummary.coverageText, titleKey: "history.route.summary.coverage")
        }
    }

    /// 要約の1項目を描画します。
    ///
    /// 責務: 値を等幅数字で強調し、その下に見出しを添えた1項目を作ります。
    /// - Parameters:
    ///   - value: 整形済みの値。
    ///   - titleKey: 見出しのローカライズキー。
    /// - Returns: 1項目の View。
    private func item(value: String, titleKey: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: IOSDrivingRouteDetailMetrics.summaryItemSpacing) {
            Text(value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(titleKey)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
#endif
