#if os(macOS)
import SwiftUI

/// macOS専用のAppleアカウントログイン画面を描画します。
struct MacOSLoginView: View {
    /// アクセシビリティ設定で動きを抑える必要があるかどうかです。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// Dynamic Typeの現在の文字サイズ分類です。
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 親から引き継いだ現在のロケールです。
    @Environment(\.locale) private var locale

    /// Applicationが提供する現在の認証状態です。
    let state: AuthenticationState

    /// ログイン画面の型付き操作をApplicationへ通知します。
    let send: (AuthenticationAction) -> Void

    /// Macウインドウの利用可能領域へ追従するライト／ダーク両対応のログイン画面を描画します。
    ///
    /// 責務: macOS認証状態を2ペイン分割または縦積み構成のウェルカムカードとして提示します。
    var body: some View {
        GeometryReader { proxy in
            let metrics = MacOSLoginMetrics.resolve(
                size: proxy.size,
                usesAccessibilityText: dynamicTypeSize.isAccessibilitySize
            )

            ZStack {
                DesignColorTokens.backgroundGrouped
                    .ignoresSafeArea()

                switch metrics.layout {
                case .split:
                    splitLayout(metrics: metrics)
                case .singleColumn:
                    singleColumnLayout(metrics: metrics, height: proxy.size.height)
                }
            }
            .animation(accessibilityReduceMotion ? nil : .snappy, value: state.phase)
            .animation(accessibilityReduceMotion ? nil : .snappy, value: state.failure)
        }
        .sheet(isPresented: disclaimerBinding) {
            MacOSLoginDisclaimerView(
                dismiss: { send(.disclaimerDismissed) },
                accept: { send(.disclaimerAccepted) }
            )
            .environment(\.locale, locale)
        }
        .task {
            send(.appeared)
        }
        .frame(minWidth: 640, minHeight: 420)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-login-screen")
    }

    /// Application状態と免責事項シートの表示を双方向に結び付けます。
    private var disclaimerBinding: Binding<Bool> {
        Binding(
            get: { state.isDisclaimerPresented },
            set: { isPresented in
                if !isPresented {
                    send(.disclaimerDismissed)
                }
            }
        )
    }

    /// 横長ウインドウで左ペイン（ブランド・機能紹介）と右ペイン（認証）を左右に配置します。
    ///
    /// 責務: macOS標準の2カラム分割ウェルカムウィンドウを構成します。
    /// - Parameter metrics: ウインドウ寸法から解決した余白と構成規則。
    /// - Returns: 左右2カラムのmacOSログインカード。
    private func splitLayout(metrics: MacOSLoginMetrics) -> some View {
        let cardShape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        return HStack(spacing: 0) {
            MacOSLoginShowcasePane(isCompact: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(width: 1)
            authPane(isCompact: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: 880, minHeight: 500, maxHeight: 580)
        .background(DesignColorTokens.backgroundElevated, in: cardShape)
        .clipShape(cardShape)
        .overlay {
            cardShape.strokeBorder(DesignColorTokens.separator, lineWidth: 1)
        }
        .shadow(color: Color.black.opacity(0.08), radius: 24, y: 8)
        .padding(metrics.outerPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 小さいウインドウまたは拡大文字で左右ペインを縦積みスクロール構成にします。
    ///
    /// 責務: 狭いウインドウや文字拡大環境でも操作が見切れない縦積みカードを構成します。
    /// - Parameters:
    ///   - metrics: ウインドウ寸法から解決した表示規則。
    ///   - height: 中央配置に用いる表示領域の高さ。
    /// - Returns: スクロール可能な一列構成のmacOSログインカード。
    private func singleColumnLayout(metrics: MacOSLoginMetrics, height: CGFloat) -> some View {
        let cardShape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        return ScrollView {
            VStack(spacing: 0) {
                MacOSLoginShowcasePane(isCompact: true)
                Rectangle()
                    .fill(DesignColorTokens.separator)
                    .frame(height: 1)
                authPane(isCompact: true)
            }
            .frame(maxWidth: min(metrics.contentMaxWidth, 600))
            .background(DesignColorTokens.backgroundElevated, in: cardShape)
            .clipShape(cardShape)
            .overlay {
                cardShape.strokeBorder(DesignColorTokens.separator, lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.08), radius: 20, y: 6)
            .padding(metrics.outerPadding)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// 右側または下側の認証操作ペインを生成します。
    ///
    /// 責務: サインイン開始と免責事項導線のアクションを認証ペインへ接続します。
    /// - Parameter isCompact: コンパクト余白を使用するかどうか。
    /// - Returns: 認証ペインView。
    private func authPane(isCompact: Bool) -> some View {
        MacOSLoginAuthPane(
            state: state,
            isCompact: isCompact,
            onSignIn: { send(state.failure == nil ? .loginTapped : .retryTapped) },
            onOpenDisclaimer: { send(state.failure == nil ? .loginTapped : .retryTapped) }
        )
    }
}
#endif
