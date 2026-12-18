#if os(iOS)
import SwiftUI

/// iPhone のセッション解析で数値帯ランキングを推定滞在時間と構成比で示すカードです。
struct IOSSessionLogAnalysisDurationRankingCard: View {
    /// ランキング見出しのローカライズキーです。
    let title: LocalizedStringKey
    /// 集計方法の説明のローカライズキーです。
    let subtitle: LocalizedStringKey
    /// 滞在時間順の数値帯です。
    let bands: [SessionDurationBand]
    /// 数値帯書式のローカライズキーです。
    let unitKey: String
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 数値帯の順位またはデータ不足を表示します。
    ///
    /// 責務: 1 件の時間帯ランキングを `DesignSurfaceStyle.contentCard` の順位カードへ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text(title)
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(subtitle)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if bands.isEmpty {
                Text("analysis.overview.ranking_empty")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                rankingList(formatter: formatter)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 数値帯ランキングの行一覧です。
    ///
    /// 責務: 順位・帯域ラベル・構成比・滞在時間を区切り線付きで縦に並べます。
    /// - Parameter formatter: ロケール適用済みの文字列整形器。
    /// - Returns: ランキング一覧の View。
    private func rankingList(formatter: SessionLogAnalysisTextFormatter) -> some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            ForEach(Array(bands.enumerated()), id: \.element.id) { index, band in
                if index > 0 {
                    Divider()
                }
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text((index + 1).formatted(.number.locale(locale)))
                        .designNumericFont(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(width: 24, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: formatter.bandText(band, key: unitKey))
                            .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                        Text(band.proportion.formatted(.percent.precision(.fractionLength(0)).locale(locale)))
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                    Spacer()
                    Text(verbatim: formatter.durationText(band.duration))
                        .designNumericFont(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
        }
    }
}
#endif
