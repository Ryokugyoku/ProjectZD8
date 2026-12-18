#if os(macOS)
import SwiftUI

/// macOS のセッション解析で数値帯ランキングを推定滞在時間と構成比で示すカードです。
struct MacOSSessionLogAnalysisDurationRankingCard: View {
    /// ランキング見出しのローカライズキーです。
    let title: LocalizedStringKey
    /// 集計方法の説明のローカライズキーです。
    let subtitle: LocalizedStringKey
    /// 滞在時間順の数値帯です。
    let bands: [SessionDurationBand]
    /// 数値帯書式のローカライズキーです。
    let unitKey: String
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 数値帯の順位またはデータ不足を表示します。
    ///
    /// 責務: 1 件の時間帯ランキングを Content Card として描画します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(title)
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(subtitle)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if bands.isEmpty {
                Text("analysis.overview.ranking_empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                VStack(spacing: DesignSpacingTokens.sm) {
                    ForEach(Array(bands.enumerated()), id: \.element.id) { index, band in
                        row(index: index, band: band, formatter: formatter)
                    }
                }
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 1 件の数値帯の順位・範囲・構成比・滞在時間を表示します。
    ///
    /// 責務: 1 件の数値帯と順位を等幅数字付きのランキング行へ変換します。
    /// - Parameters:
    ///   - index: 0 始まりの順位。
    ///   - band: 表示する数値帯。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: ランキングの 1 行。
    private func row(index: Int, band: SessionDurationBand, formatter: SessionLogAnalysisTextFormatter) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("\(index + 1)")
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.bold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 24, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: formatter.bandText(band, key: unitKey))
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(band.proportion, format: .percent.precision(.fractionLength(0)).locale(locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            Text(verbatim: formatter.durationText(band.duration))
                .designNumericFont(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
