#if os(macOS)
import SwiftUI

/// macOS ホームの画面ルートです。統合ツールバーと状態に応じた接続準備／走行セッション表示を構成します。
///
/// リアルタイム表示は `LiveTelemetry` の画面部品を名指しせず、差し込み口として受け取ります。
struct MacOSHomeView<LiveTelemetryPanel: View>: View {
    /// メインコンテンツの最大幅（pt）です。
    private static var contentMaxWidth: CGFloat { 1_260 }

    /// ホームに表示する状態です。
    let state: MacOSHomeState
    /// ホームの操作を AppShell へ通知するクロージャです。
    let send: (MacOSHomeAction) -> Void
    /// AppShell が差し込むリアルタイム表示パネルです。
    private let liveTelemetryPanel: LiveTelemetryPanel

    /// 表示状態、操作の通知先、差し込むパネルを受け取ります。
    ///
    /// 責務: ホームの画面ルートを、状態・操作の通知先・パネル差し込み口へ結び付けます。
    /// - Parameters:
    ///   - state: ホームに表示する状態。
    ///   - send: ホームの操作の通知先。
    ///   - liveTelemetryPanel: 未接続・接続中のどちらの配置にも出すリアルタイム表示パネル。
    init(
        state: MacOSHomeState,
        send: @escaping (MacOSHomeAction) -> Void,
        @ViewBuilder liveTelemetryPanel: () -> LiveTelemetryPanel
    ) {
        self.state = state
        self.send = send
        self.liveTelemetryPanel = liveTelemetryPanel()
    }

    /// 統合ツールバーとスクロール領域を描画します。
    ///
    /// 責務: ホームの配置を切り替え、ツールバーとカードの操作をホームの操作へ変換します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                switch state.screen.layout {
                case .adapterSetup:
                    adapterSetupContent
                case .connectedSession:
                    connectedSessionContent
                }
            }
            .padding(.horizontal, DesignSpacingTokens.xl)
            .padding(.vertical, DesignSpacingTokens.xl)
            .frame(maxWidth: Self.contentMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .scrollIndicators(.hidden)
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle("home.nav.title")
        .toolbar {
            homeToolbarContent
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-home-screen")
    }

    /// 統合ツールバーのアイテム群です。
    @ToolbarContentBuilder
    private var homeToolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            MacOSHomeConnectionStatusChip(status: state.connectionStatus)
        }
        ToolbarItem(placement: .primaryAction) {
            toolbarActionButton(state.toolbarItem)
        }
    }

    /// 統合ツールバー右端に配置する主要アクションボタンです。
    ///
    /// 責務: `MacOSHomeState.ToolbarItemContent` に応じた接続・設定・切断ボタンを構築します。
    /// - Parameter item: ツールバーボタンの表示仕様と操作。
    /// - Returns: アクセシビリティ識別子付きのツールバーボタン。
    private func toolbarActionButton(_ item: MacOSHomeState.ToolbarItemContent) -> some View {
        Button {
            if let action = item.action {
                send(action)
            }
        } label: {
            Label(LocalizedStringKey(item.titleKey), systemImage: item.symbolName)
        }
        .buttonStyle(.borderedProminent)
        .tint(item.isDestructive ? DesignColorTokens.destructiveRed : DesignColorTokens.accentCyan)
        .disabled(!item.isEnabled)
        .accessibilityIdentifier(item.accessibilityIdentifier)
    }

    /// 未接続時の配置です。見出し、パネル（失敗や終了理由のバナー）、アダプターカードの順に並べます。
    @ViewBuilder
    private var adapterSetupContent: some View {
        MacOSHomeHeading()
        liveTelemetryPanel
        MacOSHomeAdapterCard(
            content: state.screen.adapterCard,
            onConnect: { send(.vehicleConnectionRequested($0)) },
            onSetupAdapter: { send(.adapterSetupRequested) }
        )
    }

    /// 接続中の配置です。セッション見出しのすぐ下に主要値から始まるパネルを並べます。
    @ViewBuilder
    private var connectedSessionContent: some View {
        if let sessionHeader = state.screen.sessionHeader {
            MacOSHomeSessionHeader(content: sessionHeader)
        }
        liveTelemetryPanel
    }
}
#endif
