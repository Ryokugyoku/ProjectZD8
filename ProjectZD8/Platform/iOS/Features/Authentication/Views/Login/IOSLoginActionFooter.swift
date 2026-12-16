#if os(iOS)
import SwiftUI

/// iOSログイン画面下部のサインイン操作・進捗・失敗バナー・免責事項導線を表示します。
struct IOSLoginActionFooter: View {
    /// 現在の外観モード（ライト／ダーク）です。
    @Environment(\.colorScheme) private var colorScheme

    /// Applicationが提供する現在の認証状態です。
    let state: AuthenticationState

    /// Appleアカウントでのログインまたは再試行操作です。
    let onSignIn: () -> Void

    /// 免責事項モーダルを開く操作です。
    let onOpenDisclaimer: () -> Void

    /// 認証状態に応じたアクションボタン、進捗表示、エラーバナー、免責案内を描画します。
    ///
    /// 責務: ライト／ダーク両対応の高コントラストな認証操作と同意導線を提供します。
    var body: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            if state.phase == .signedOut, let failure = state.failure {
                failureBanner(for: failure)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            primaryControl
                .frame(minHeight: 52)

            VStack(spacing: DesignSpacingTokens.xs) {
                Text("auth.consent_hint")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button("auth.disclaimer.title", action: onOpenDisclaimer)
                    .font(DesignTypographyTokens.footnote.weight(.medium))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .disabled(state.phase != .signedOut)
            }
            .padding(.top, DesignSpacingTokens.xs)
        }
    }

    /// 現在の認証段階に応じた主操作または進行表示です。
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
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(DesignRadiusTokens.shape(DesignRadiusTokens.md))
        }
        .buttonStyle(.plain)
        .foregroundStyle(foregroundColor)
        .background(backgroundColor, in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
        .shadow(color: DesignColorTokens.textPrimary.opacity(0.08), radius: 8, y: 3)
        .accessibilityIdentifier("ios-auth-login")
    }

    /// サインインボタンと同等の高さを保つ進行状態インジケータです。
    ///
    /// 責務: ライト／ダーク両モードで視認できる進行中表示をレイアウト揺れなく描画します。
    /// - Parameter key: 進行中段階を表すローカライズキー。
    /// - Returns: 進行状態インジケータ。
    private func progressIndicator(_ key: LocalizedStringKey) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .tint(DesignColorTokens.accentCyan)
            Text(key)
                .font(DesignTypographyTokens.subheadline.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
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
    /// - Returns: iOS向け認証失敗バナー。
    private func failureBanner(for failure: AuthenticationFailure) -> some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            WarningTriangleIcon(size: 14)
            Text(failureMessage(for: failure))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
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
