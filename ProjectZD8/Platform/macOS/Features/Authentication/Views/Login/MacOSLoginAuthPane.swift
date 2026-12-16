#if os(macOS)
import SwiftUI

/// macOSログイン画面の右ペイン（開始見出し・Appleサインイン・進捗・失敗バナー・免責事項導線）を表示します。
struct MacOSLoginAuthPane: View {
    /// 現在の外観モード（ライト／ダーク）です。
    @Environment(\.colorScheme) private var colorScheme

    /// Applicationが提供する現在の認証状態です。
    let state: AuthenticationState

    /// 上下ペインを縦積み表示するコンパクト構成かどうかです。
    let isCompact: Bool

    /// Appleアカウントでのログインまたは再試行操作です。
    let onSignIn: () -> Void

    /// 免責事項モーダルを開く操作です。
    let onOpenDisclaimer: () -> Void

    /// クリーンなシステム面上に認証見出し・Appleサインイン操作・免責事項リンクを配置します。
    ///
    /// 責務: ライト／ダーク両対応の高コントラストなmacOS認証ペインを描画します。
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: isCompact ? DesignSpacingTokens.md : DesignSpacingTokens.xl)

            VStack(spacing: DesignSpacingTokens.xl) {
                headingSection
                authenticationControls
            }
            .frame(maxWidth: 320)

            Spacer(minLength: isCompact ? DesignSpacingTokens.lg : DesignSpacingTokens.xl)

            footerLinks
        }
        .padding(isCompact ? DesignSpacingTokens.xl : 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 開始メッセージとiCloud同期の説明見出しです。
    private var headingSection: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            Text("auth.welcome.get_started.title")
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.center)
            Text("auth.welcome.get_started.subtitle")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 現在の認証段階に応じた失敗表示・進行状態・サインインボタンです。
    private var authenticationControls: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            if state.phase == .signedOut, let failure = state.failure {
                failureBanner(for: failure)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            primaryControl
                .frame(minHeight: 46)
        }
    }

    /// 認証段階ごとの主操作または進行インジケータです。
    @ViewBuilder
    private var primaryControl: some View {
        switch state.phase {
        case .checkingSession:
            progressIndicator("auth.checking")
        case .signingIn:
            progressIndicator("auth.signing_in")
        case .revokingSession:
            progressIndicator("auth.signing_out")
        case .signedOut:
            signInButton
        case .signedIn, .deletingAccount:
            EmptyView()
        }
    }

    /// 外観モードに応じた高コントラスト配色のAppleサインインボタンです。
    private var signInButton: some View {
        let backgroundColor: Color = colorScheme == .dark ? .white : .black
        let foregroundColor: Color = colorScheme == .dark ? .black : .white

        return Button(action: onSignIn) {
            Label("auth.continue_with_apple", systemImage: "apple.logo")
                .font(DesignTypographyTokens.cardTitle)
                .frame(maxWidth: .infinity, minHeight: 46)
                .contentShape(DesignRadiusTokens.shape(DesignRadiusTokens.md))
        }
        .buttonStyle(.plain)
        .foregroundStyle(foregroundColor)
        .background(backgroundColor, in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
        .shadow(color: DesignColorTokens.textPrimary.opacity(0.08), radius: 8, y: 3)
        .keyboardShortcut(.defaultAction)
        .accessibilityIdentifier("macos-auth-login")
    }

    /// サインインボタンと同等の高さを保つ進行状態インジケータです。
    ///
    /// 責務: ライト／ダーク両モードで視認できる進行中表示をレイアウト揺れなく描画します。
    /// - Parameter key: 進行中段階を表すローカライズキー。
    /// - Returns: macOS向け進行状態インジケータ。
    private func progressIndicator(_ key: LocalizedStringKey) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
            Text(key)
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
        .overlay {
            DesignRadiusTokens.shape(DesignRadiusTokens.md)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    /// 認証失敗と再試行可能であることを伝える警告バナーです。
    ///
    /// 責務: 認証失敗を警告トークン配色で読みやすく表示します。
    /// - Parameter failure: Applicationが保持する認証失敗種別。
    /// - Returns: macOS向け認証失敗バナー。
    private func failureBanner(for failure: AuthenticationFailure) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            WarningTriangleIcon(size: 13)
            Text(failureMessage(for: failure))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.md)
        .background(
            DesignColorTokens.warningPeakOrange.opacity(0.12),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
        .overlay {
            DesignRadiusTokens.shape(DesignRadiusTokens.md)
                .strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.4), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
    }

    /// 同意案内と免責事項リンクを表示する下部領域です。
    private var footerLinks: some View {
        VStack(spacing: DesignSpacingTokens.xs) {
            Text("auth.consent_hint")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onOpenDisclaimer) {
                Text("auth.disclaimer.title")
                    .underline()
            }
            .buttonStyle(.plain)
            .font(DesignTypographyTokens.footnote.weight(.medium))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .disabled(state.phase != .signedOut)
        }
    }

    /// Applicationの認証失敗をローカライズ表示キーへ変換します。
    ///
    /// 責務: 認証失敗種別をユーザー向けの再試行メッセージキーへ写像します。
    /// - Parameter failure: Applicationが保持する認証失敗種別。
    /// - Returns: ローカライズ文字列キー。
    private func failureMessage(for failure: AuthenticationFailure) -> LocalizedStringKey {
        switch failure {
        case .remoteLogoutPersistenceFailed:
            "auth.error.remote_logout_persistence"
        case .sessionCheckFailed:
            "auth.error.session_check"
        case .serviceUnavailable:
            "auth.error.unavailable"
        case .signInFailed:
            "auth.error.sign_in"
        }
    }
}
#endif
