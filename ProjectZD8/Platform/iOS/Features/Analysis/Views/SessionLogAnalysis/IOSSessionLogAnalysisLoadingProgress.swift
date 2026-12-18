#if os(iOS)
import SwiftUI

/// iPhone のセッション解析で逐次変換済み件数を全 Raw ログ件数に対する進捗として示します。
struct IOSSessionLogAnalysisLoadingProgress: View {
    /// 変換済みの時系列件数です。
    let loadedCount: Int
    /// 全 Raw ログ件数です。未確定なら `nil` です。
    let totalCount: Int?
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 変換済み件数と全件数の進捗を表示します。
    ///
    /// 責務: 変換済み件数と全件数を、等幅数字ラベル付きの進捗バーへ変換します。
    var body: some View {
        ProgressView(value: Double(loadedCount), total: Double(max(totalCount ?? loadedCount, 1))) {
            Text("analysis.loading")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        } currentValueLabel: {
            Text("\(formattedCount(loadedCount)) / \(formattedCount(totalCount ?? loadedCount))")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .tint(DesignColorTokens.accentCyan)
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard)
    }

    /// 件数を環境ロケールで整形します。
    ///
    /// 責務: 整数値をロケール準拠の桁区切り文字列へ変換します。
    /// - Parameter value: 整形対象の件数。
    /// - Returns: ロケール準拠の数値文字列。
    private func formattedCount(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }
}
#endif
