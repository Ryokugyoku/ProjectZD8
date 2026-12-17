#if os(macOS)
import SwiftUI

/// macOS のセッション詳細で、走行ルートの要約（長さ・記録できた時間・記録できた割合）を並べます。
struct MacOSConnectionSessionDetailRouteSummary: View {
    /// 整形済みの要約の文字列です。
    let summary: DrivingRouteSummaryText
    /// 項目を横に並べる時に `true`、縦に並べる時に `false` です。
    let isHorizontal: Bool

    /// 要約の 3 項目を描画します。
    ///
    /// 責務: 3 つの項目を、指定された向きに見出しと等幅数字の値の組で並べます。
    var body: some View {
        let layout = isHorizontal
            ? AnyLayout(HStackLayout(alignment: .top, spacing: DesignSpacingTokens.xl))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: DesignSpacingTokens.md))
        layout {
            item(titleKey: "history.route.summary.length", value: summary.lengthText)
            item(titleKey: "history.route.summary.recorded_duration", value: summary.recordedDurationText)
            item(titleKey: "history.route.summary.coverage", value: summary.coverageText)
        }
    }

    /// 要約の 1 項目を描画します。
    ///
    /// 責務: 項目の見出しと値を縦に重ね、読み上げでは 1 つの要素にまとめます。
    /// - Parameters:
    ///   - titleKey: 見出しのローカライズキー。
    ///   - value: 整形済みの値。
    /// - Returns: 1 項目の View。
    private func item(titleKey: LocalizedStringKey, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
