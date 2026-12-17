#if os(iOS)
import SwiftUI

/// 未接続時のホームで、デフォルトアダプターの状態と接続・設定の主要操作をまとめたカードです。
struct IOSHomeAdapterCard: View {
    /// 表示するアダプターカードの内容です。
    let content: HomeAdapterCardContent
    /// 接続先を添えて接続開始を通知するクロージャです。
    let onConnect: (OBDConnectionEndpoint) -> Void
    /// アダプター設定の開始を通知するクロージャです。
    let onSetupAdapter: () -> Void

    /// アダプターの記号、名称、接続準備ステータス、主要操作を縦に並べます。
    ///
    /// 責務: 1件のアダプターカード内容を `DesignSurfaceStyle.contentCard` 上に描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: DesignSpacingTokens.lg) {
                    adapterSymbol
                    adapterIdentity
                }
                VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                    adapterSymbol
                    adapterIdentity
                }
            }
            primaryAction
        }
        .padding(IOSHomeMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSHomeMetrics.cardCornerRadius))
    }

    /// デフォルトアダプターの検出可否を示す記号枠です。
    private var adapterSymbol: some View {
        let symbolColor = content.isDetected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary
        let shape = DesignRadiusTokens.shape(IOSHomeMetrics.adapterSymbolCornerRadius)
        return ZStack {
            shape.fill(symbolColor.opacity(0.12))
            Image(systemName: content.adapterSymbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(symbolColor)
        }
        .frame(width: IOSHomeMetrics.adapterSymbolSize, height: IOSHomeMetrics.adapterSymbolSize)
        .accessibilityHidden(true)
    }

    /// デフォルトアダプターの名称と常駐監視を反映した状態です。
    private var adapterIdentity: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text("home.adapter.eyebrow")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .tracking(1.0)
                .foregroundStyle(DesignColorTokens.textSecondary)
            adapterTitle
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text(LocalizedStringKey(content.statusKey))
            } icon: {
                Image(systemName: content.statusSymbol)
            }
            .font(DesignTypographyTokens.footnote.weight(.semibold))
            .foregroundStyle(content.statusTone.color)
            .fixedSize(horizontal: false, vertical: true)
        }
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
        Button {
            if let endpoint { onConnect(endpoint) }
        } label: {
            Text("home.action.connect")
                .font(DesignTypographyTokens.cardTitle)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .controlSize(.large)
        .disabled(endpoint == nil)
        .accessibilityIdentifier("ios-home-connect")
    }

    /// アダプター設定へ進むボタンと補足です。
    private var setupAdapterButton: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Button(action: onSetupAdapter) {
                Label("home.action.setup_adapter", systemImage: "arrow.right.circle.fill")
                    .font(DesignTypographyTokens.cardTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .accessibilityIdentifier("ios-home-setup-adapter")
            Text("home.action.setup_hint")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }
}
#endif
