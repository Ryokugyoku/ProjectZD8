#if os(iOS)
import SwiftUI

/// iOS ホームの画面ルートです。未接続時はアダプターの接続準備を、接続中は車両＆接続バナーとリアルタイム表示を並べます。
///
/// リアルタイム表示は LiveTelemetry の画面部品を名指しせず、差し込み口として受け取ります。
struct IOSHomeView<LiveTelemetryPanel: View, WarningHeader: View>: View {
    /// ホームに表示する状態です。
    let state: IOSHomeState
    /// ホームの操作を AppShell へ通知するクロージャです。
    let send: (IOSHomeAction) -> Void
    /// 上部設定歯車ボタン押下時に設定シートを開くクロージャです。
    let openSettings: () -> Void
    /// スクロール領域先頭に差し込む警告ヘッダーです。
    private let warningHeader: WarningHeader
    /// AppShell が差し込むリアルタイム表示パネルです。
    private let liveTelemetryPanel: LiveTelemetryPanel

    /// 現在の Dynamic Type 設定です。
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// 表示状態、操作の通知先、警告ヘッダー、差し込むパネルを受け取ります。
    ///
    /// 責務: ホームの画面ルートを、状態と操作の通知先、警告ヘッダー、リアルタイムパネルの差し込み口へ結び付けます。
    /// - Parameters:
    ///   - state: ホームに表示する状態。
    ///   - send: ホームの操作の通知先。
    ///   - openSettings: 上部設定歯車ボタン押下時に設定シートを開くクロージャ。
    ///   - warningHeader: スクロール先頭に差し込む警告カード群。
    ///   - liveTelemetryPanel: 未接続・接続中のどちらの配置にも出すリアルタイム表示パネル。
    init(
        state: IOSHomeState,
        send: @escaping (IOSHomeAction) -> Void,
        openSettings: @escaping () -> Void = {},
        @ViewBuilder warningHeader: () -> WarningHeader,
        @ViewBuilder liveTelemetryPanel: () -> LiveTelemetryPanel
    ) {
        self.state = state
        self.send = send
        self.openSettings = openSettings
        self.warningHeader = warningHeader()
        self.liveTelemetryPanel = liveTelemetryPanel()
    }

    /// 配置の種類に応じて部品を縦に並べ、Apple HIG 準拠のラージナビゲーションバーと単一主要アクションを提供します。
    ///
    /// 責務: ホームの配置を切り替え、ナビゲーションバー操作と画面内操作をホームの操作へ変換します。
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: IOSHomeMetrics.sectionSpacing) {
                warningHeader
                switch state.screen.layout {
                case .adapterSetup:
                    adapterSetupContent
                case .connectedSession:
                    connectedSessionContent
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.top, IOSHomeMetrics.topPadding)
            .padding(.bottom, IOSHomeMetrics.bottomPadding)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .navigationTitle(LocalizedStringKey("home.nav.title"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .tint(DesignColorTokens.accentCyan)
                .accessibilityLabel(Text("ios.navigation.settings"))
                .accessibilityIdentifier("ios-home-settings-button")
            }
            if let item = state.toolbarItem {
                ToolbarItem(placement: .topBarTrailing) {
                    toolbarActionButton(item)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-home-screen")
    }

    /// ナビゲーションバー右端に配置する接続中の停止操作ボタンです。
    ///
    /// 責務: 渡されたツールバー表示仕様をボタンとアクセシビリティ属性へ変換します。
    /// - Parameter item: ツールバーボタンの表示内容。
    /// - Returns: 描画する停止操作ボタン。
    private func toolbarActionButton(_ item: IOSHomeState.ToolbarItemContent) -> some View {
        Button(role: item.isDestructive ? .destructive : nil) {
            if let action = item.action {
                send(action)
            }
        } label: {
            Label(LocalizedStringKey(item.titleKey), systemImage: item.symbolName)
        }
        .tint(item.isDestructive ? DesignColorTokens.destructiveRed : DesignColorTokens.accentCyan)
        .disabled(!item.isEnabled)
        .accessibilityIdentifier(item.accessibilityIdentifier)
    }

    /// 未接続時の配置です。コンパクトなブランド＆見出し、状態パネル、アダプターカードの順に並べます。
    @ViewBuilder
    private var adapterSetupContent: some View {
        IOSHomeBrandHeader()
        IOSHomeHeading()
        liveTelemetryPanel
        IOSHomeAdapterCard(
            content: state.screen.adapterCard,
            onConnect: { send(.vehicleConnectionRequested($0)) },
            onSetupAdapter: { send(.adapterSetupRequested) }
        )
    }

    /// 接続中の配置です。車両＆接続バナーのすぐ下にリアルタイム表示パネルを並べます。
    @ViewBuilder
    private var connectedSessionContent: some View {
        if let sessionHeader = state.screen.sessionHeader {
            IOSHomeSessionHeader(content: sessionHeader)
        }
        liveTelemetryPanel
    }

    /// 文字サイズに応じた左右の余白です。
    private var horizontalPadding: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? IOSHomeMetrics.accessibilityHorizontalPadding : IOSHomeMetrics.horizontalPadding
    }
}

extension IOSHomeView where WarningHeader == EmptyView {
    /// 警告ヘッダーを省略して iOS ホーム画面を生成する互換イニシャライザです。
    ///
    /// 責務: 既存呼び出し元向けに警告ヘッダーを `EmptyView` として主イニシャライザへ委譲します。
    /// - Parameters:
    ///   - state: ホームに表示する状態。
    ///   - send: ホームの操作の通知先。
    ///   - openSettings: 上部設定歯車ボタン押下時に設定シートを開くクロージャ。
    ///   - liveTelemetryPanel: 未接続・接続中のどちらの配置にも出すリアルタイム表示パネル。
    init(
        state: IOSHomeState,
        send: @escaping (IOSHomeAction) -> Void,
        openSettings: @escaping () -> Void = {},
        @ViewBuilder liveTelemetryPanel: () -> LiveTelemetryPanel
    ) {
        self.init(
            state: state,
            send: send,
            openSettings: openSettings,
            warningHeader: { EmptyView() },
            liveTelemetryPanel: liveTelemetryPanel
        )
    }
}
#endif
