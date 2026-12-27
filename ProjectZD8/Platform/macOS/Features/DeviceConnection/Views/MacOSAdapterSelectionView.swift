#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOSで指定された接続役割の利用可能な接続済みアダプター候補を接続方式別に表示します。
struct MacOSAdapterSelectionView: View {
    /// 現在の設定ロケール環境です。
    @Environment(\.locale) private var locale

    /// この候補選択画面が設定するアダプターの接続役割です。
    let slot: AdapterConnectionRole

    /// 候補一覧と探索状態を含む現在の設定表示状態です。
    let state: MacOSSettingsState

    /// 候補探索と選択操作をプレゼンテーションモデルへ通知します。
    let send: (MacOSSettingsAction) -> Void

    /// 呼び出し元との互換用ウインドウ寸法です。
    let metrics: MacOSAppShellMetrics

    /// 接続方式、候補一覧、再探索操作を持つ選択画面を提供します。
    ///
    /// 責務: 指定された接続役割のアダプター候補を接続方式別に比較できるモーダルとして描画します。
    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            discoveryContent
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(height: 1)
            footer
        }
        .background(DesignColorTokens.backgroundGrouped)
        .frame(
            minWidth: MacOSAdapterModalMetrics.selectionMinWidth,
            idealWidth: MacOSAdapterModalMetrics.selectionIdealWidth,
            maxWidth: MacOSAdapterModalMetrics.selectionMaxWidth,
            minHeight: MacOSAdapterModalMetrics.selectionMinHeight,
            idealHeight: MacOSAdapterModalMetrics.selectionIdealHeight,
            maxHeight: MacOSAdapterModalMetrics.selectionMaxHeight
        )
        .sheet(
            isPresented: Binding(
                get: { state.inspectedAdapter != nil },
                set: { if !$0 { send(.adapterDetailsDismissed) } }
            )
        ) {
            if let adapter = state.inspectedAdapter {
                MacOSAdapterConnectionDetailView(
                    adapter: adapter,
                    hasAssignmentConflict: state.hasAdapterAssignmentConflict,
                    send: send
                )
                .environment(\.locale, locale)
            }
        }
        .accessibilityIdentifier("macos-\(slot.rawValue)-adapter-selection")
    }

    /// 選択画面の目的と接続方式切り替えを表示します。
    private var header: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: "cable.connector.horizontal")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(width: MacOSAdapterModalMetrics.headerIconSize, height: MacOSAdapterModalMetrics.headerIconSize)
                    .background(DesignColorTokens.accentCyan.opacity(0.14), in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(slot.selectionTitle)
                        .font(DesignTypographyTokens.sectionTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("settings.adapter.selector.description")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }

            Picker(
                "settings.adapter.selector.mode",
                selection: Binding(get: { state.adapterTransportMode }, set: { send(.adapterTransportModeSelected($0)) })
            ) {
                ForEach(AdapterTransportMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-adapter-transport-mode")
        }
        .padding(DesignSpacingTokens.lg)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 現在の探索状態に対応する候補領域です。
    @ViewBuilder
    private var discoveryContent: some View {
        switch state.adapterDiscoveryStatus {
        case .idle, .searching:
            VStack(spacing: DesignSpacingTokens.md) {
                ProgressView()
                    .controlSize(.large)
                Text("settings.adapter.selector.searching")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("macos-adapter-searching")
        case .loaded where state.discoveredAdapters.isEmpty:
            ContentUnavailableView(
                "settings.adapter.selector.empty.title",
                systemImage: state.adapterTransportMode.systemImage,
                description: Text("settings.adapter.selector.empty.description")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("macos-adapter-empty")
        case .loaded:
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(state.discoveredAdapters.enumerated()), id: \.element.id) { index, adapter in
                        if index > 0 {
                            Rectangle().fill(DesignColorTokens.separatorSubtle).frame(height: 1)
                        }
                        candidateButton(for: adapter)
                    }
                }
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
                .padding(DesignSpacingTokens.lg)
            }
            .scrollIndicators(.automatic)
        case .failed:
            ContentUnavailableView(
                "settings.adapter.selector.failed.title",
                systemImage: "exclamationmark.triangle.fill",
                description: Text("settings.adapter.selector.failed.description")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityIdentifier("macos-adapter-discovery-failed")
        }
    }

    /// 選択画面下部の再探索と終了操作です。
    private var footer: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button {
                send(.adapterRefreshRequested)
            } label: {
                Label("settings.adapter.selector.refresh", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.adapterDiscoveryStatus == .searching)
            .accessibilityIdentifier("macos-adapter-refresh")

            Spacer(minLength: 0)

            Button("settings.adapter.selector.cancel") {
                send(.adapterSelectionCancelled)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 1件の候補を名称と短縮識別情報を持つ選択行として生成します。
    ///
    /// 責務: 1件のアダプター候補を詳細確認へ進める選択操作として描画します。
    /// - Parameter adapter: 表示対象のアダプター候補。
    /// - Returns: 名称が取得できない場合も識別可能な候補ボタン。
    private func candidateButton(for adapter: DiscoveredAdapter) -> some View {
        Button {
            send(.adapterCandidateSelected(adapter))
        } label: {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: adapter.transportMode.systemImage)
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .frame(width: MacOSAdapterModalMetrics.candidateIconSize, height: MacOSAdapterModalMetrics.candidateIconSize)
                    .background(DesignColorTokens.accentCyan.opacity(0.12), in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(adapter.displayName)
                        .font(DesignTypographyTokens.body.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(adapter.systemIdentifier)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: DesignSpacingTokens.xs)

                Image(systemName: "info.circle")
                    .font(DesignTypographyTokens.callout)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, DesignSpacingTokens.lg)
            .padding(.vertical, DesignSpacingTokens.md)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-adapter-candidate-\(adapter.id)")
    }
}

/// macOSアダプター選択画面で使う接続方式表示を提供します。
private extension AdapterTransportMode {
    /// 接続方式のローカライズ済み名称です。
    var title: LocalizedStringKey {
        switch self {
        case .usb:
            "settings.adapter.transport.usb"
        case .bluetooth:
            "settings.adapter.transport.bluetooth"
        }
    }

    /// 接続方式を表すSF Symbol名です。
    var systemImage: String {
        switch self {
        case .usb:
            "cable.connector"
        case .bluetooth:
            "antenna.radiowaves.left.and.right"
        }
    }
}
#endif
