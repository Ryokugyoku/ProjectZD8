#if os(iOS)
import SwiftUI

/// Screen #28 案A 用のデータ元 3 種バッジ・実験的隔離オレンジ警告バナー・インライン通知を描画する専用部品です。
struct IOSPIDExplorerOriginBadge: View {
    /// バッジ部品が描画する表示モード種別です。
    enum Variant: Equatable {
        /// 単一データ元バッジ（管理者公式・コミュニティ承認済み・端末独自）です。
        case single(IOSPIDExplorerPresentation.OriginBadge, showsCount: Bool = false)
        /// 3 種のデータ元件数を横並びで示すサマリーバーです。
        case summary(PIDExplorerState.DataOriginSummary)
        /// 画面上部に常時配置する `experimental` オレンジ警告バナーです。
        case experimentalBanner(IOSPIDExplorerPresentation.ExperimentalWarningBanner)
        /// 行内表示用の小さな `experimental` オレンジピルバッジです。
        case experimentalPill
        /// 画面内・シート内で完結表示するエラー／警告／通知インラインバナーです。
        case inlineBanner(IOSPIDExplorerPresentation.InlineBanner, onDismiss: (() -> Void)? = nil)

        /// 等値比較のためクロージャを除いた内容比較を行います。
        ///
        /// 責務: SwiftUI の描画差分判定向けにバリアント等値性を評価します。
        static func == (lhs: Variant, rhs: Variant) -> Bool {
            switch (lhs, rhs) {
            case let (.single(lBadge, lShows), .single(rBadge, rShows)):
                lBadge == rBadge && lShows == rShows
            case let (.summary(lSummary), .summary(rSummary)):
                lSummary == rSummary
            case let (.experimentalBanner(lBanner), .experimentalBanner(rBanner)):
                lBanner == rBanner
            case (.experimentalPill, .experimentalPill):
                true
            case let (.inlineBanner(lBanner, _), .inlineBanner(rBanner, _)):
                lBanner == rBanner
            default:
                false
            }
        }
    }

    /// 描画対象の表示バリアントです。
    let variant: Variant

    /// バリアントを指定してバッジまたは警告バナーを生成します。
    ///
    /// 責務: 指定された表示種別を保持し、対応する視覚表現へ振り分けます。
    init(_ variant: Variant) {
        self.variant = variant
    }

    /// `IOSPIDExplorerPresentation.SemanticTone` をデザインシステム色へ変換します。
    ///
    /// 責務: シアン主軸・オレンジ警告限定・グリーン・レッド・ニュートラルを統一配色で解決します。
    static func toneColor(for tone: IOSPIDExplorerPresentation.SemanticTone) -> Color {
        switch tone {
        case .accentCyan: DesignColorTokens.accentCyan
        case .warningOrange: DesignColorTokens.warningPeakOrange
        case .healthyGreen: DesignColorTokens.connectedGreen
        case .criticalRed: DesignColorTokens.destructiveRed
        case .neutral: DesignColorTokens.textSecondary
        }
    }

    /// 指定バリアントに応じたバッジ・サマリー・オレンジ警告・インラインバナーを描画します。
    ///
    /// 責務: 各部品を Apple HIG 準拠の余白・等幅数字・意味的配色で描画します。
    var body: some View {
        switch variant {
        case let .single(badge, showsCount):
            singleBadgeView(badge, showsCount: showsCount)
        case let .summary(summary):
            summaryView(summary)
        case let .experimentalBanner(banner):
            experimentalBannerView(banner)
        case .experimentalPill:
            experimentalPillView
        case let .inlineBanner(banner, onDismiss):
            inlineBannerView(banner, onDismiss: onDismiss)
        }
    }

    /// 単一のデータ元ピルバッジを描画します。
    ///
    /// 責務: アイコン・ローカライズ名称・任意件数（等幅数字）を角丸背景で包みます。
    private func singleBadgeView(
        _ badge: IOSPIDExplorerPresentation.OriginBadge,
        showsCount: Bool
    ) -> some View {
        let tint = Self.toneColor(for: badge.tone)
        let corner = IOSPIDExplorerPresentation.Layout.badgeCornerRadius
        return HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: badge.symbolName)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(showsCount ? badge.shortLabelKey : badge.titleKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(tint)
            if showsCount {
                Text("\(badge.count)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(tint)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(tint.opacity(0.12), in: DesignRadiusTokens.shape(corner))
    }

    /// 3 種のデータ元バッジ（管理者公式・コミュニティ承認済み・端末独自）を横並び表示します。
    ///
    /// 責務: カタログ由来別件数を等幅数字付きピルとして一覧表示します。
    private func summaryView(_ summary: PIDExplorerState.DataOriginSummary) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                ForEach(IOSPIDExplorerPresentation.originBadges(from: summary)) { badge in
                    singleBadgeView(badge, showsCount: true)
                }
            }
        }
        .accessibilityIdentifier("ios-pid-explorer-origin-summary")
    }

    /// 画面上部常時表示の `experimental` オレンジ警告バナーを描画します。
    ///
    /// 責務: 実験的データ収集対象であり通常統計・AI要約・全体解析から除外される旨を強調表示します。
    private func experimentalBannerView(
        _ banner: IOSPIDExplorerPresentation.ExperimentalWarningBanner
    ) -> some View {
        let tint = Self.toneColor(for: banner.tone)
        let shape = DesignRadiusTokens.shape(IOSPIDExplorerPresentation.Layout.badgeCornerRadius)
        return VStack(alignment: .leading, spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
            HStack(spacing: IOSPIDExplorerPresentation.Layout.compactSpacing) {
                Image(systemName: banner.symbolName)
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(banner.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.xs)
                experimentalPillView
            }
            Text(LocalizedStringKey(banner.messageKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12), in: shape)
        .overlay {
            shape.strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("ios-pid-explorer-experimental-banner")
    }

    /// 行内・見出し向けの小さなオレンジ `experimental` ピルバッジです。
    private var experimentalPillView: some View {
        DesignStatusCapsuleBadge(
            titleKey: "pid_explorer.badge.experimental",
            foregroundColor: DesignColorTokens.warningPeakOrange,
            backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
        )
    }

    /// 専用画面・シート内のインラインエラー／警告／通知バナーを描画します。
    ///
    /// 責務: 閉じた画面内でエラーや完了通知を表示し、任意の解除操作を受け付けます。
    private func inlineBannerView(
        _ banner: IOSPIDExplorerPresentation.InlineBanner,
        onDismiss: (() -> Void)?
    ) -> some View {
        let tint = Self.toneColor(for: banner.tone)
        let shape = DesignRadiusTokens.shape(IOSPIDExplorerPresentation.Layout.badgeCornerRadius)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: banner.symbolName)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(banner.messageKey))
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: DesignSpacingTokens.xs)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(LocalizedStringKey("common.close"))
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("ios-pid-explorer-inline-banner")
    }
}
#endif
