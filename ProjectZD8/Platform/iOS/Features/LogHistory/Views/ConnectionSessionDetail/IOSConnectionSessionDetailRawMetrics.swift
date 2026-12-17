#if os(iOS)
import SwiftUI

/// iPhone のセッション詳細で、実在する LogHistory 指標（経過時間・距離・Raw件数・容量・判定・終了理由）を表示します。
struct IOSConnectionSessionDetailRawMetrics: View {
    /// 経過時間の整形済み文字列です。
    let elapsedText: String
    /// 走行距離の整形済み文字列です。未記録時は `"-"`。
    let distanceText: String
    /// Raw ログの記録件数の表示文字列です。
    let recordCountText: String
    /// Raw ログの容量の表示文字列です。
    let byteCountText: String
    /// セッションの正式データ判定表示文字列です。
    let dispositionText: String
    /// 観測済み終了理由の表示文字列です。
    let endReasonText: String

    /// 数値指標グリッドと判定・終了理由の行を描画します。
    ///
    /// 責務: LogHistory が保持する実在指標のみを等幅数字で並べ、未実装操作やデコード済み値は扱いません。
    @ViewBuilder
    var body: some View {
        metricRow(titleKey: "history.detail.elapsed", value: elapsedText, systemImage: "timer", tint: DesignColorTokens.accentCyan)
        metricRow(titleKey: "history.detail.distance", value: distanceText, systemImage: "road.lanes", tint: DesignColorTokens.accentCyan)
        metricRow(titleKey: "history.raw.records", value: recordCountText, systemImage: "number", tint: DesignColorTokens.textSecondary)
        metricRow(titleKey: "history.raw.bytes", value: byteCountText, systemImage: "externaldrive.fill", tint: DesignColorTokens.textSecondary)
        metricRow(titleKey: "history.detail.disposition.title", value: dispositionText, systemImage: "checkmark.seal", tint: DesignColorTokens.textSecondary)
        metricRow(titleKey: "history.detail.end_reason", value: endReasonText, systemImage: "flag", tint: DesignColorTokens.textSecondary)
    }

    /// 1件の指標行を構築します。
    ///
    /// 責務: アイコン・見出し・等幅数字の値を `.insetGrouped` 内の1行として配置します。
    /// - Parameters:
    ///   - titleKey: 指標見出しのローカライズキー。
    ///   - value: 表示する値文字列。
    ///   - systemImage: 指標のアイコン名。
    ///   - tint: アイコンの表示色。
    /// - Returns: 指標の1行ビュー。
    private func metricRow(
        titleKey: LocalizedStringKey,
        value: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Label {
                Text(titleKey)
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
            } icon: {
                Image(systemName: systemImage)
                    .foregroundStyle(tint)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            Text(value)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }
}
#endif
