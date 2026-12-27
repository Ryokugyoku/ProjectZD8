#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhoneで指定スロットへ割り当てるBluetooth候補（BLE・Bluetooth Classic）を表示します。
struct IOSAdapterSelectionView: View {
    /// 現在の設定ロケール環境です。
    @Environment(\.locale) private var locale

    /// Bluetooth候補を割り当てるアダプタースロットです。
    let slot: AdapterConnectionRole

    /// 候補一覧とBluetooth探索状態を含む現在の設定表示状態です。
    let state: IOSSettingsState

    /// 候補探索と選択操作をプレゼンテーションモデルへ通知します。
    let send: (IOSSettingsAction) -> Void

    /// Bluetooth候補一覧と再探索およびキャンセル操作を提供します。
    ///
    /// 責務: iPhoneで指定スロット向けBluetooth候補を接続前に確認できる選択画面として描画します。
    var body: some View {
        NavigationStack {
            discoveryContent
                .navigationTitle(slot.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("settings.adapter.selector.cancel") {
                            send(.adapterSelectionCancelled)
                        }
                        .accessibilityIdentifier("ios-adapter-selection-cancel")
                    }

                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            send(.bluetoothRefreshRequested)
                        } label: {
                            Label("settings.adapter.selector.refresh", systemImage: "arrow.clockwise")
                        }
                        .accessibilityIdentifier("ios-adapter-refresh")
                    }
                }
        }
        .tint(DesignColorTokens.accentCyan)
        .sheet(
            isPresented: Binding(
                get: { state.inspectedAdapter != nil },
                set: { isPresented in
                    if !isPresented { send(.adapterDetailsDismissed) }
                }
            )
        ) {
            if let adapter = state.inspectedAdapter {
                IOSAdapterConnectionDetailView(
                    adapter: adapter,
                    slot: slot,
                    hasAssignmentConflict: state.hasAdapterAssignmentConflict,
                    send: send
                )
                .environment(\.locale, locale)
            }
        }
        .accessibilityIdentifier("ios-adapter-selection-\(slot.rawValue)")
    }

    /// 現在のBluetooth探索状態に対応する候補領域です。
    @ViewBuilder
    private var discoveryContent: some View {
        switch state.bluetoothDiscoveryStatus {
        case .idle, .searching:
            VStack(spacing: DesignSpacingTokens.lg) {
                ProgressView()
                    .controlSize(.large)
                    .tint(DesignColorTokens.accentCyan)
                Text("ios.settings.adapter.selector.searching")
                    .font(DesignTypographyTokens.body.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignColorTokens.backgroundGrouped)
            .accessibilityIdentifier("ios-adapter-searching")
        case .loaded where state.discoveredAdapters.isEmpty:
            ContentUnavailableView(
                "settings.adapter.selector.empty.title",
                systemImage: "antenna.radiowaves.left.and.right.slash",
                description: Text("ios.settings.adapter.selector.empty.description")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignColorTokens.backgroundGrouped)
            .accessibilityIdentifier("ios-adapter-empty")
        case .loaded:
            List {
                Section {
                    ForEach(state.discoveredAdapters) { adapter in
                        IOSAdapterSelectionCandidateButton(adapter: adapter) {
                            send(.adapterCandidateSelected(adapter))
                        }
                        .listRowBackground(DesignColorTokens.backgroundElevated)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(DesignColorTokens.backgroundGrouped)
        case let .unavailable(reason):
            unavailableView(for: reason)
        case .failed:
            ContentUnavailableView(
                "settings.adapter.selector.failed.title",
                systemImage: "exclamationmark.triangle.fill",
                description: Text("ios.settings.adapter.selector.failed.description")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DesignColorTokens.backgroundGrouped)
            .accessibilityIdentifier("ios-adapter-discovery-failed")
        }
    }

    /// Bluetooth利用不可理由に対応する説明表示を生成します。
    ///
    /// 責務: 1件のBluetooth利用不可理由を空一覧と区別できる説明として描画します。
    /// - Parameter reason: CoreBluetooth状態から変換された利用不可理由。
    /// - Returns: OFF、未許可、非対応を個別に案内する利用不可表示。
    private func unavailableView(for reason: IOSBluetoothUnavailableReason) -> some View {
        ContentUnavailableView(
            reason.title,
            systemImage: reason.systemImage,
            description: Text(reason.description)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DesignColorTokens.backgroundGrouped)
        .accessibilityIdentifier("ios-adapter-unavailable-\(reason.identifier)")
    }
}

/// iOSのBluetooth利用不可理由に対応する表示情報を提供します。
private extension IOSBluetoothUnavailableReason {
    /// 利用不可理由を識別するアクセシビリティ向け文字列です。
    var identifier: String {
        switch self {
        case .poweredOff:
            "powered-off"
        case .unauthorized:
            "unauthorized"
        case .unsupported:
            "unsupported"
        }
    }

    /// 利用不可理由を示すローカライズ済み見出しです。
    var title: LocalizedStringKey {
        switch self {
        case .poweredOff:
            "ios.settings.adapter.unavailable.powered_off.title"
        case .unauthorized:
            "ios.settings.adapter.unavailable.unauthorized.title"
        case .unsupported:
            "ios.settings.adapter.unavailable.unsupported.title"
        }
    }

    /// 利用不可理由への対応を示すローカライズ済み説明です。
    var description: LocalizedStringKey {
        switch self {
        case .poweredOff:
            "ios.settings.adapter.unavailable.powered_off.description"
        case .unauthorized:
            "ios.settings.adapter.unavailable.unauthorized.description"
        case .unsupported:
            "ios.settings.adapter.unavailable.unsupported.description"
        }
    }

    /// 利用不可理由を表すSF Symbol名です。
    var systemImage: String {
        switch self {
        case .poweredOff:
            "antenna.radiowaves.left.and.right.slash"
        case .unauthorized:
            "hand.raised.fill"
        case .unsupported:
            "iphone.slash"
        }
    }
}
#endif
