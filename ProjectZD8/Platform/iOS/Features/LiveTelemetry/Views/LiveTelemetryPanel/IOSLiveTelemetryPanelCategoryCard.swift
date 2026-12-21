#if os(iOS)
import SwiftUI
import ZD8Domain

/// テレメトリ詳細グループ内で 1 分類の収録数と代表値を示す遷移行です。
struct IOSLiveTelemetryPanelCategoryCard: View {
    /// 表示する PID 分類です。
    let category: OBDPIDCategory
    /// 分類に含まれる応答済み PID の数です。
    let count: Int
    /// 分類の代表値です。分類が空なら `nil` です。
    let representative: OBDPIDSample?

    /// 数値の整形と言語書式に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 分類のアイコン、名称、項目数、代表値、遷移インジケーターを横に並べます。
    ///
    /// 責務: 1件の PID 分類をグループ化リスト内の Apple HIG 準拠行として描画します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            categoryIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(category.nameKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: countText)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            if let representative {
                representativeValue(representative)
            }
            Image(systemName: "chevron.right")
                .font(DesignTypographyTokens.caption.weight(.bold))
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
        .padding(.horizontal, IOSLiveTelemetryPanelMetrics.categoryRowHorizontalPadding)
        .padding(.vertical, IOSLiveTelemetryPanelMetrics.categoryRowVerticalPadding)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// 現在のロケール書式で整形した分類内項目数の文字列です。
    private var countText: String {
        let format = String(localized: "telemetry.category.count", locale: locale)
        return String(format: format, locale: locale, Int64(count))
    }

    /// 分類を表す記号を角丸の枠に入れた表示です。
    private var categoryIcon: some View {
        let shape = DesignRadiusTokens.shape(IOSLiveTelemetryPanelMetrics.categoryIconCornerRadius)
        return Image(systemName: LiveTelemetrySampleSymbols.categorySymbol(for: category))
            .font(.body.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .frame(width: IOSLiveTelemetryPanelMetrics.categoryIconSize, height: IOSLiveTelemetryPanelMetrics.categoryIconSize)
            .background(DesignColorTokens.accentCyan.opacity(0.12), in: shape)
    }

    /// 代表値の数値と単位を右寄せで示します。
    ///
    /// 責務: 1件の代表サンプルを等幅数字の数値と単位の縦並び表示へ変換します。
    /// - Parameter sample: 分類の代表サンプル。
    /// - Returns: 数値と単位の縦並び。
    private func representativeValue(_ sample: OBDPIDSample) -> some View {
        let isCaution = LiveTelemetrySampleEmphasis.evaluate(sample) == .caution
        return VStack(alignment: .trailing, spacing: 2) {
            Text(verbatim: LiveTelemetrySampleFormatter().primaryValueText(sample, locale: locale))
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
            if !sample.unit.isEmpty {
                Text(verbatim: sample.unit)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
            }
        }
    }
}
#endif
