#if os(iOS)
import SwiftUI

/// iOS専用のAppleアカウントログイン画面を描画します。
struct IOSLoginView: View {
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

    /// iPhoneとiPadの利用可能領域へ追従するライト／ダーク両対応のログイン画面を描画します。
    ///
    /// 責務: iOS認証状態を表示領域に応じた一列または二列のウェルカム画面として提示します。
    var body: some View {
        GeometryReader { proxy in
            let metrics = IOSLoginMetrics.resolve(
                size: proxy.size,
                usesAccessibilityText: dynamicTypeSize.isAccessibilitySize
            )

            ZStack {
                backgroundGradient
                switch metrics.layout {
                case .singleColumn:
                    singleColumnLayout(metrics: metrics, height: proxy.size.height)
                case .split:
                    splitLayout(metrics: metrics, height: proxy.size.height)
                }
            }
            .animation(accessibilityReduceMotion ? nil : .snappy, value: state.phase)
            .animation(accessibilityReduceMotion ? nil : .snappy, value: state.failure)
        }
        .sheet(isPresented: disclaimerBinding) {
            IOSLoginDisclaimerView(
                dismiss: { send(.disclaimerDismissed) },
                accept: { send(.disclaimerAccepted) }
            )
            .environment(\.locale, locale)
        }
        .task {
            send(.appeared)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-login-screen")
    }

    /// ライト／ダーク両対応の静かなシステム背景グラデーションです。
    private var backgroundGradient: some View {
        LinearGradient(
            colors: [
                DesignColorTokens.backgroundPrimary,
                DesignColorTokens.backgroundGrouped
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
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

    /// iPhone縦向きやiPad縦向きでブランド・機能紹介・認証操作を一列に配置します。
    ///
    /// 責務: 一列構成でスクロール量に関係なくログイン操作へ届くウェルカム画面を構成します。
    /// - Parameters:
    ///   - metrics: 現在の表示領域から解決した寸法。
    ///   - height: 下部固定しない場合に内容を縦配置するための表示領域の高さ。
    /// - Returns: iOS一列構成のログイン画面。
    private func singleColumnLayout(metrics: IOSLoginMetrics, height: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: metrics.sectionSpacing) {
                IOSLoginBrandHeader(
                    alignment: .center,
                    isCompact: metrics.usesCompactHeight,
                    usesDisplayTitle: metrics.usesDisplayTitle
                )
                IOSLoginFeatureList(isCompact: metrics.usesCompactHeight)
                    .padding(.vertical, DesignSpacingTokens.sm)
                if !metrics.docksAuthenticationPanel {
                    actionFooter
                        .padding(.top, DesignSpacingTokens.sm)
                }
            }
            .frame(maxWidth: metrics.contentMaxWidth)
            .padding(.horizontal, metrics.horizontalPadding)
            .padding(.top, metrics.usesCompactHeight ? DesignSpacingTokens.lg : DesignSpacingTokens.xl)
            .padding(.bottom, DesignSpacingTokens.xl)
            .frame(maxWidth: .infinity, minHeight: metrics.docksAuthenticationPanel ? nil : height)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if metrics.docksAuthenticationPanel {
                dockedFooter(metrics: metrics)
            }
        }
    }

    /// iPad横向きやiPhone横向きでブランド紹介と認証パネルを左右へ分割します。
    ///
    /// 責務: 二列構成で各列を独立スクロールさせ、見切れのないログイン配置を構成します。
    /// - Parameters:
    ///   - metrics: 現在の表示領域から解決した寸法。
    ///   - height: 列の最小高さとして使う表示領域の高さ。
    /// - Returns: iOS二列構成のログイン画面。
    private func splitLayout(metrics: IOSLoginMetrics, height: CGFloat) -> some View {
        HStack(spacing: metrics.columnSpacing) {
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.sectionSpacing) {
                    IOSLoginBrandHeader(
                        alignment: .leading,
                        isCompact: metrics.usesCompactHeight,
                        usesDisplayTitle: metrics.usesDisplayTitle
                    )
                    IOSLoginFeatureList(isCompact: metrics.usesCompactHeight)
                }
                .frame(maxWidth: metrics.contentMaxWidth, alignment: .leading)
                .padding(.vertical, DesignSpacingTokens.xl)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)

            ScrollView {
                splitAuthenticationCard
                    .padding(.vertical, DesignSpacingTokens.xl)
                    .frame(minHeight: height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .frame(width: metrics.panelWidth)
        }
        .frame(maxWidth: metrics.contentMaxWidth + metrics.columnSpacing + metrics.panelWidth)
        .padding(.horizontal, metrics.horizontalPadding)
        .frame(maxWidth: .infinity)
    }

    /// iPhone縦向きで画面下端へ固定するフッター容器です。
    ///
    /// 責務: 認証ボタンと免責事項案内をSafe Area下端へ安定配置します。
    /// - Parameter metrics: 余白と最大幅を決める寸法。
    /// - Returns: 画面下部固定のフッター。
    private func dockedFooter(metrics: IOSLoginMetrics) -> some View {
        actionFooter
            .frame(maxWidth: metrics.contentMaxWidth)
            .padding(.horizontal, metrics.horizontalPadding)
            .padding(.top, DesignSpacingTokens.md)
            .padding(.bottom, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity)
            .background {
                Rectangle()
                    .fill(DesignColorTokens.backgroundGrouped.opacity(0.94))
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(DesignColorTokens.separatorSubtle)
                            .frame(height: 1)
                    }
                    .ignoresSafeArea(edges: .bottom)
            }
    }

    /// 二列構成の右列に表示するカード状の認証操作パネルです。
    private var splitAuthenticationCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("auth.welcome.get_started.title")
                    .font(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("auth.welcome.get_started.subtitle")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            actionFooter
        }
        .padding(DesignSpacingTokens.xl)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.xl))
    }

    /// サインイン操作と免責事項導線を含む共通フッター部品です。
    private var actionFooter: some View {
        IOSLoginActionFooter(
            state: state,
            onSignIn: { send(state.failure == nil ? .loginTapped : .retryTapped) },
            onOpenDisclaimer: { send(state.failure == nil ? .loginTapped : .retryTapped) }
        )
    }
}
#endif
