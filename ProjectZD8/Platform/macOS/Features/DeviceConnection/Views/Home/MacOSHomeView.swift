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
    /// 応答が確認できている PID 件数です。受信中かつ 1 件以上の時のみ値を持ちます。
    let respondingPIDCount: Int?
    /// ホームの操作を AppShell へ通知するクロージャです。
    let send: (MacOSHomeAction) -> Void
    /// AppShell が差し込むリアルタイム表示パネルです。
    private let liveTelemetryPanel: LiveTelemetryPanel

    /// 表示状態、応答 PID 件数、操作の通知先、差し込むパネルを受け取ります。
    ///
    /// 責務: ホームの画面ルートを、状態・応答 PID 件数・操作の通知先・パネル差し込み口へ結び付けます。
    /// - Parameters:
    ///   - state: ホームに表示する状態。
    ///   - respondingPIDCount: 受信中に表示する応答 PID 件数。未接続時や件数 0 の時は `nil`。
    ///   - send: ホームの操作の通知先。
    ///   - liveTelemetryPanel: 未接続・接続中のどちらの配置にも出すリアルタイム表示パネル。
    init(
        state: MacOSHomeState,
        respondingPIDCount: Int? = nil,
        send: @escaping (MacOSHomeAction) -> Void,
        @ViewBuilder liveTelemetryPanel: () -> LiveTelemetryPanel
    ) {
        self.state = state
        self.respondingPIDCount = respondingPIDCount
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

    /// 統合ツールバーの左右アイテム群です。
    @ToolbarContentBuilder
    private var homeToolbarContent: some ToolbarContent {
        if state.connectionStatus.isVerifiedConnected, let respondingPIDCount, respondingPIDCount > 0 {
            ToolbarItem(placement: .navigation) {
                respondingPIDPill(count: respondingPIDCount)
            }
        }
        ToolbarItem(placement: .primaryAction) {
            MacOSHomeConnectionStatusChip(status: state.connectionStatus)
        }
        ToolbarItem(placement: .primaryAction) {
            toolbarActionButton(state.toolbarItem)
        }
    }

    /// 受信中かつ応答 PID 件数がある時にツールバー左へ表示する PID 件数ピルです。
    ///
    /// 責務: 応答中の PID 件数を等幅数字のコンパクトなピルとして表示します。
    /// - Parameter count: 応答中の PID 件数。
    /// - Returns: 応答 PID 件数ピル。
    private func respondingPIDPill(count: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Circle()
                .fill(DesignColorTokens.accentCyan)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(count, format: .number)
                .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("telemetry.status.responding_count")
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(
            DesignColorTokens.backgroundElevated,
            in: Capsule(style: DesignRadiusTokens.cornerStyle)
        )
        .overlay {
            Capsule(style: DesignRadiusTokens.cornerStyle)
                .strokeBorder(DesignColorTokens.separator, lineWidth: 1)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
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
