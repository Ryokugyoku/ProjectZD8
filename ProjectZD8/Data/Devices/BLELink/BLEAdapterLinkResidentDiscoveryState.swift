#if os(iOS) || os(macOS)
import Foundation
import ZD8Domain

/// 常駐Bluetoothリンク（BLE / Bluetooth Classic）の現在状態から探索統合用の接続中アダプター候補を提供するアダプターです。
@MainActor
final class BLEAdapterLinkResidentDiscoveryState: ResidentAdapterDiscoveryStatePort {
    /// 現在の常駐リンク状態です。
    private let linkState: @MainActor () -> AdapterLinkState
    /// 現在の常駐リンクへ設定された既定アダプター設定です。
    private let activePreference: @MainActor () -> DefaultAdapterPreference?

    /// 常駐BLEリンクから状態と設定を読み取るアダプターを生成します。
    ///
    /// 責務: `BLEAdapterLink` への読み取り専用参照を `ResidentAdapterDiscoveryStatePort` へ適合させます。
    /// - Parameter link: 状態参照先の常駐BLEリンク。
    convenience init(link: BLEAdapterLink) {
        self.init(
            linkState: { [weak link] in link?.state ?? .idle },
            activePreference: { [weak link] in link?.activePreference }
        )
    }

    /// 常駐リンクルーターから状態と設定を読み取るアダプターを生成します。
    ///
    /// 責務: `RoutingAdapterLink` への読み取り専用参照を `ResidentAdapterDiscoveryStatePort` へ適合させます。
    /// - Parameter link: 状態参照先の常駐リンクルーター。
    convenience init(link: RoutingAdapterLink) {
        self.init(
            linkState: { [weak link] in link?.state ?? .idle },
            activePreference: { [weak link] in link?.activePreference }
        )
    }

    /// 状態と設定の読み取りクロージャを注入して生成します。
    ///
    /// 責務: テスト可能な境界として常駐リンク状態と設定の読み取り手段を固定します。
    /// - Parameters:
    ///   - linkState: 現在の常駐リンク状態を返すクロージャ。
    ///   - activePreference: 現在の対象設定を返すクロージャ。
    init(
        linkState: @escaping @MainActor () -> AdapterLinkState,
        activePreference: @escaping @MainActor () -> DefaultAdapterPreference?
    ) {
        self.linkState = linkState
        self.activePreference = activePreference
    }

    /// 常駐リンクが現在接続・探索・接続試行中のBluetoothアダプター候補を返します。
    ///
    /// 責務: `DefaultAdapterPreference.matches` と一致する識別情報を持つ接続中候補（BLE/Classic）を生成します。
    /// - Returns: `.ready` / `.discovering` / `.connecting` 中の非デモBluetoothアダプター候補。該当なしやDemo時は `nil`。
    func connectedBluetoothAdapter() -> DiscoveredAdapter? {
        guard let connectionState = discoveredConnectionState(for: linkState()),
              let preference = activePreference(),
              preference.transportMode == .bluetooth,
              !preference.isDemoAdapter,
              let adapterID = resolvedAdapterID(for: preference) else {
            return nil
        }
        return DiscoveredAdapter(
            id: adapterID,
            transportMode: .bluetooth,
            connectionTransport: preference.connectionTransport,
            displayName: preference.displayName,
            systemIdentifier: preference.systemIdentifier,
            isConnected: true,
            connectionState: connectionState
        )
    }

    /// 既定アダプター設定を検証し、探索候補へ設定する安定識別子を解決します。
    ///
    /// 責務: BLEのUUIDまたはClassicの非空システム識別子を検証し、非空の `adapterID` があれば優先して返します。
    /// - Parameter preference: 検証対象の既定アダプター設定。
    /// - Returns: 妥当な識別情報なら探索候補の `id`、不正または非対象方式なら `nil`。
    private func resolvedAdapterID(for preference: DefaultAdapterPreference) -> String? {
        switch preference.connectionTransport {
        case .bluetoothLowEnergy:
            guard let identifier = UUID(uuidString: preference.systemIdentifier) else {
                return nil
            }
            return preference.adapterID.isEmpty
                ? "bluetooth-low-energy:\(identifier.uuidString)"
                : preference.adapterID
        case .bluetoothClassic:
            let trimmedIdentifier = preference.systemIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedIdentifier.isEmpty else {
                return nil
            }
            return preference.adapterID.isEmpty
                ? "bluetooth-classic:\(trimmedIdentifier)"
                : preference.adapterID
        case .serial:
            return nil
        }
    }

    /// 常駐リンク状態から探索候補の接続状態を解決します。
    ///
    /// 責務: 接続中と見なすリンク段階だけを `DiscoveredAdapterConnectionState` へ変換します。
    /// - Parameter state: 現在の常駐リンク状態。
    /// - Returns: 接続中または接続試行中なら対応する状態、それ以外は `nil`。
    private func discoveredConnectionState(for state: AdapterLinkState) -> DiscoveredAdapterConnectionState? {
        switch state {
        case .ready, .discovering:
            .connected
        case .connecting:
            .connecting
        case .idle, .awaitingPeripheral, .disconnected:
            nil
        }
    }
}
#endif
