#if os(macOS)
import SwiftUI
import ZD8Domain

/// 未接続時の macOS ホームで、デフォルトアダプターの状態と接続・設定の主要操作をまとめたカードです。
struct MacOSHomeAdapterCard: View {
    /// アダプターアイコン枠の寸法（pt）です。
    private static let symbolFrameSize: CGFloat = 64

    /// 表示するアダプターカードの内容です。
    let content: HomeAdapterCardContent
    /// 接続先を添えて接続開始を通知するクロージャです。
    let onConnect: (OBDConnectionEndpoint) -> Void
    /// アダプター設定の開始を通知するクロージャです。
    let onSetupAdapter: () -> Void

    /// ウインドウ幅に応じて、アダプターの情報と主要操作を横並びまたは縦並びで描画します。
    ///
    /// 責務: 1件のアダプターカード内容をシステム背景カードへ描画します。
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: DesignSpacingTokens.xl) {
                adapterIdentity
                Spacer(minLength: DesignSpacingTokens.lg)
                primaryAction
            }
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                adapterIdentity
                primaryAction
            }
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// デフォルトアダプターの記号、名称、状態表示です。
    private var adapterIdentity: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
            adapterSymbol
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("home.adapter.eyebrow")
                    .font(DesignTypographyTokens.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                adapterTitle
                    .font(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(2)
                Label(LocalizedStringKey(content.statusKey), systemImage: content.statusSymbol)
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(content.statusTone.color)
            }
        }
    }

    /// デフォルトアダプターの検出可否を示す記号です。
    private var adapterSymbol: some View {
        let accent = content.isDetected ? DesignColorTokens.accentCyan : content.statusTone.color
        return ZStack {
            Circle().fill(accent.opacity(0.12))
            Circle().strokeBorder(accent.opacity(0.28), lineWidth: 1)
            Image(systemName: content.adapterSymbol)
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(accent)
        }
        .frame(width: Self.symbolFrameSize, height: Self.symbolFrameSize)
        .accessibilityHidden(true)
    }

    /// 設定済みならアダプター名をそのまま、未設定なら未設定の文言を出します。
    private var adapterTitle: Text {
        if let adapterName = content.adapterName {
            Text(verbatim: adapterName)
        } else {
            Text(LocalizedStringKey(HomeAdapterCardContent.notConfiguredTitleKey))
        }
    }

    /// 検出状態に応じた主要操作です。
    @ViewBuilder
    private var primaryAction: some View {
        switch content.primaryAction {
        case let .connect(endpoint):
            connectButton(endpoint)
        case .setupAdapter:
            setupAdapterButton
        }
    }

    /// 接続を開始するボタンです。接続先がない時は押せない状態で出します。
    ///
    /// 責務: 1件の接続先を接続開始の操作へ結び付けます。
    /// - Parameter endpoint: 接続先。`nil` ならボタンを無効にします。
    /// - Returns: 接続ボタン。
    private func connectButton(_ endpoint: OBDConnectionEndpoint?) -> some View {
        Button("home.action.connect") {
            if let endpoint { onConnect(endpoint) }
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .controlSize(.large)
        .disabled(endpoint == nil)
        .accessibilityIdentifier("macos-home-connect")
    }

    /// アダプター設定へ進むボタンと補足です。
    private var setupAdapterButton: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Button(action: onSetupAdapter) {
                Label("home.action.setup_adapter", systemImage: "arrow.right.circle.fill")
                    .font(DesignTypographyTokens.callout.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("macos-home-setup-adapter")
            Text("home.action.setup_hint")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
