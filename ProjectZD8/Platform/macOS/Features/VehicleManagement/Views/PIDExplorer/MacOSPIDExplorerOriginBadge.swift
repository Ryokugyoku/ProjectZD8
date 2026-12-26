#if os(macOS)
import SwiftUI

/// macOS 独自 PID 探索画面で使用するデータ元 3 種バッジ・`experimental` 警告バナー・インライン通知を描画します。
struct MacOSPIDExplorerOriginBadge: View {
    /// 描画するバッジまたはバナーの種別です。
    enum Variant: Equatable {
        /// データ元 3 種（管理者公式・コミュニティ承認済み・端末独自）の識別バッジです。
        case origin(MacOSPIDExplorerPresentation.OriginBadge, showCount: Bool = false)
        /// 実験的／未校正 PID を示すオレンジ色のピルバッジです。
        case experimentalPill
        /// 画面上部に常時配置する `experimental` 隔離警告バナーです。
        case experimentalBanner(MacOSPIDExplorerPresentation.ExperimentalWarningBanner)
        /// 操作結果・失敗・警告を示すインライン通知バナーです。
        case inlineBanner(MacOSPIDExplorerPresentation.InlineBanner, dismissAction: (() -> Void)? = nil)

        /// 等価比較ではクロージャを除外して表示内容のみを比較します。
        ///
        /// 責務: SwiftUI の再描画差分判定でインラインバナー種別を安全に比較します。
        static func == (lhs: Variant, rhs: Variant) -> Bool {
            switch (lhs, rhs) {
            case let (.origin(lBadge, lShow), .origin(rBadge, rShow)):
                return lBadge == rBadge && lShow == rShow
            case (.experimentalPill, .experimentalPill):
                return true
            case let (.experimentalBanner(lBanner), .experimentalBanner(rBanner)):
                return lBanner == rBanner
            case let (.inlineBanner(lBanner, _), .inlineBanner(rBanner, _)):
                return lBanner == rBanner
            default:
                return false
            }
        }
    }

    /// 描画対象のバリアントです。
    let variant: Variant

    /// データ元バッジまたは警告・通知バナーを描画します。
    ///
    /// 責務: `SemanticTone` をデザインシステムの配色トークンへ解決し、統一された視覚階層で表示します。
    @ViewBuilder
    var body: some View {
        switch variant {
        case let .origin(badge, showCount):
            originBadgeView(badge, showCount: showCount)
        case .experimentalPill:
            experimentalPillView
        case let .experimentalBanner(banner):
            experimentalBannerView(banner)
        case let .inlineBanner(banner, dismissAction):
            inlineBannerView(banner, dismissAction: dismissAction)
        }
    }

    /// データ元 3 種バッジ（公式・コミュニティ承認済み・端末独自）を描画します。
    ///
    /// 責務: アイコン・短縮タイトル・任意件数を等幅数字付きカプセルとして表現します。
    private func originBadgeView(
        _ badge: MacOSPIDExplorerPresentation.OriginBadge,
        showCount: Bool
    ) -> some View {
        let tint = Self.color(for: badge.tone)
        return HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: badge.symbolName)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(badge.shortLabelKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(tint)
            if showCount {
                Text("\(badge.count)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 3)
        .background(tint.opacity(0.12), in: Capsule(style: DesignRadiusTokens.cornerStyle))
        .overlay {
            Capsule(style: DesignRadiusTokens.cornerStyle)
                .strokeBorder(tint.opacity(0.32), lineWidth: 1)
        }
        .help(LocalizedStringKey(badge.titleKey))
        .accessibilityIdentifier("macos-pid-origin-badge-\(badge.id.rawValue)")
    }

    /// `experimental` 状態を示すオレンジ警告ピルバッジです。
    private var experimentalPillView: some View {
        DesignStatusCapsuleBadge(
            titleKey: "pid_explorer.badge.experimental",
            systemImage: "exclamationmark.triangle.fill",
            foregroundColor: DesignColorTokens.warningPeakOrange,
            backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.15)
        )
        .accessibilityIdentifier("macos-pid-experimental-badge")
    }

    /// 画面上部に常時配置する `experimental` オレンジ警告バナーを描画します。
    ///
    /// 責務: 実験的 PID が通常統計・AI 要約・全体解析ハブから除外される旨を常時視認可能にします。
    private func experimentalBannerView(
        _ banner: MacOSPIDExplorerPresentation.ExperimentalWarningBanner
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        let orange = Self.color(for: banner.tone)
        return HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            Image(systemName: banner.symbolName)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(orange)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(LocalizedStringKey(banner.titleKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    DesignStatusCapsuleBadge(
                        titleKey: banner.badgeKey,
                        foregroundColor: orange,
                        backgroundColor: orange.opacity(0.16)
                    )
                }
                Text(LocalizedStringKey(banner.messageKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(orange.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(orange.opacity(0.40), lineWidth: 1)
        }
        .accessibilityIdentifier("macos-pid-experimental-warning-banner")
    }

    /// エラー・警告・完了通知をインラインバナーとして描画します。
    ///
    /// 責務: 専用画面内のインライン表現に限定し、無関係な画面へエラーを流出させません。
    private func inlineBannerView(
        _ banner: MacOSPIDExplorerPresentation.InlineBanner,
        dismissAction: (() -> Void)?
    ) -> some View {
        let tint = Self.color(for: banner.tone)
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.sm)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: banner.symbolName)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(banner.messageKey))
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let dismissAction {
                Button(action: dismissAction) {
                    Image(systemName: "xmark")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("common.close"))
            }
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(tint.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
        .accessibilityIdentifier("macos-pid-inline-banner")
    }

    /// `SemanticTone` をデザインシステムの配色トークンへ解決します。
    ///
    /// 責務: プレゼンテーション層の色種別とシステムカラーを 1 箇所で対応付けます。
    static func color(for tone: MacOSPIDExplorerPresentation.SemanticTone) -> Color {
        switch tone {
        case .accentCyan: DesignColorTokens.accentCyan
        case .warningOrange: DesignColorTokens.warningPeakOrange
        case .healthyGreen: DesignColorTokens.connectedGreen
        case .criticalRed: DesignColorTokens.destructiveRed
        case .neutral: DesignColorTokens.textSecondary
        }
    }
}
#endif
