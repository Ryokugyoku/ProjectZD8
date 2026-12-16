#if os(macOS)
import SwiftUI

/// macOSでApple認証前の免責事項と明示同意操作を表示します。
struct MacOSLoginDisclaimerView: View {
    /// 免責事項を閉じる操作です。
    let dismiss: () -> Void

    /// 免責事項への同意後にApple認証を開始する操作です。
    let accept: () -> Void

    /// Macウインドウ内で読み切れる免責事項と同意操作を描画します。
    ///
    /// 責務: macOS向け免責事項を明示同意が必要なシートとして表示します。
    var body: some View {
        VStack(spacing: 0) {
            disclaimerHeader
            Divider()
            disclaimerBody
            Divider()
            disclaimerFooter
        }
        .background(DesignColorTokens.backgroundPrimary)
        .frame(minWidth: 520, idealWidth: 680, minHeight: 420, idealHeight: 620)
        .interactiveDismissDisabled()
        .accessibilityIdentifier("macos-auth-disclaimer")
    }

    /// 免責事項モーダル上部のタイトルヘッダーです。
    private var disclaimerHeader: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 46, height: 46)
                .background(
                    DesignColorTokens.accentCyan.opacity(0.12),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
                )
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("auth.disclaimer.title")
                    .font(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("auth.disclaimer.instruction")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer()
        }
        .padding(DesignSpacingTokens.xl)
    }

    /// 免責事項の項目グリッドを含むスクロール領域です。
    private var disclaimerBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                Text("auth.disclaimer.introduction")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 230), spacing: DesignSpacingTokens.md)],
                    spacing: DesignSpacingTokens.md
                ) {
                    disclaimerCard(
                        symbol: "steeringwheel",
                        titleKey: "auth.disclaimer.risk.title",
                        bodyKey: "auth.disclaimer.risk.body"
                    )
                    disclaimerCard(
                        symbol: "wrench.and.screwdriver",
                        titleKey: "auth.disclaimer.no_warranty.title",
                        bodyKey: "auth.disclaimer.no_warranty.body"
                    )
                    disclaimerCard(
                        symbol: "exclamationmark.shield",
                        titleKey: "auth.disclaimer.liability.title",
                        bodyKey: "auth.disclaimer.liability.body"
                    )
                    disclaimerCard(
                        symbol: "hand.raised.fill",
                        titleKey: "auth.disclaimer.safety.title",
                        bodyKey: "auth.disclaimer.safety.body"
                    )
                }
                Text("auth.disclaimer.legal_note")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .padding(DesignSpacingTokens.xl)
        }
    }

    /// キャンセルと同意開始ボタンを配置する下部フッターです。
    private var disclaimerFooter: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button("auth.disclaimer.cancel", action: dismiss)
                .keyboardShortcut(.cancelAction)
            Spacer()
            Button(action: accept) {
                Label("auth.disclaimer.accept", systemImage: "apple.logo")
                    .frame(minWidth: 210)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("macos-auth-disclaimer-accept")
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// 免責事項の1項目を読みやすいカードとして描画します。
    ///
    /// 責務: 1件の免責事項をmacOS用の独立した情報カードへ変換します。
    /// - Parameters:
    ///   - symbol: 項目の意味を補助するSF Symbol名。
    ///   - titleKey: ローカライズ済み見出しのキー。
    ///   - bodyKey: ローカライズ済み本文のキー。
    /// - Returns: 免責事項1件のmacOS表示。
    private func disclaimerCard(
        symbol: String,
        titleKey: LocalizedStringKey,
        bodyKey: LocalizedStringKey
    ) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 36, height: 36)
                .background(
                    DesignColorTokens.accentCyan.opacity(0.12),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.button)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text(titleKey)
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(bodyKey)
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
    }
}
#endif
