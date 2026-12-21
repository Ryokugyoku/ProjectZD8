import Foundation
import ZD8Domain

/// 設定画面のアダプター行に出す接続方式バッジと、プライマリー行の常駐リンク状態・停止理由を表す純粋型です。
///
/// SwiftUI に依存せず、`IOSSettingsAdapterRow` 側で `LocalizedStringKey` と `Tone.color` へ変換して描画します。
nonisolated struct AdapterSlotSettingsStatus: Equatable, Sendable {
    /// 何も補助表示を出さない空の状態です。
    static let empty = AdapterSlotSettingsStatus(
        transportBadgeKey: nil,
        statusKey: nil,
        statusSymbol: nil,
        statusTone: .neutral
    )

    /// 接続方式を表すバッジのローカライズキーです。未設定時は `nil` です。
    let transportBadgeKey: String?
    /// プライマリー行に出す常駐リンク状態・停止理由のローカライズキーです。不要時は `nil` です。
    let statusKey: String?
    /// `statusKey` に添える SF Symbol 名です。不要時は `nil` です。
    let statusSymbol: String?
    /// `statusKey` の意味的色調です。
    let statusTone: HomeConnectionStatus.Tone

    /// 値を受け取ってそのまま保持します。
    ///
    /// 責務: 空状態やテスト用の値を直接生成します。
    init(
        transportBadgeKey: String?,
        statusKey: String?,
        statusSymbol: String?,
        statusTone: HomeConnectionStatus.Tone
    ) {
        self.transportBadgeKey = transportBadgeKey
        self.statusKey = statusKey
        self.statusSymbol = statusSymbol
        self.statusTone = statusTone
    }

    /// スロット・選択済みアダプター・既定アダプター設定・常駐監視状態・常駐リンク状態から設定行ステータスを解決します。
    ///
    /// 責務: 選択アダプターまたはプライマリー保存設定から接続方式バッジを解決し、
    /// プライマリースロットの非デモ Bluetooth 方式に限って常駐リンク状態・停止理由を付加します。
    /// - Parameters:
    ///   - slot: 表示対象のスロット。
    ///   - selectedAdapters: 現在検出・選択されているアダプター辞書。
    ///   - defaultAdapterPreference: 保存済みのプライマリーアダプター設定。
    ///   - supervisionState: 常駐リンク監視の状態。
    ///   - linkState: 常駐リンクの状態。
    init(
        slot: AdapterConnectionRole,
        selectedAdapters: [AdapterConnectionRole: DiscoveredAdapter],
        defaultAdapterPreference: DefaultAdapterPreference? = nil,
        supervisionState: AdapterLinkSupervisionState = .standby,
        linkState: AdapterLinkState = .idle
    ) {
        let selected = selectedAdapters[slot]
        let preference = slot == .primary ? defaultAdapterPreference : nil
        let transport = selected?.connectionTransport ?? preference?.connectionTransport
        transportBadgeKey = transport.map(HomeConnectionStatus.transportBadgeKey(for:))

        guard slot == .primary, let transport else {
            statusKey = nil
            statusSymbol = nil
            statusTone = .neutral
            return
        }

        let resolved = Self.resolvePrimaryStatus(
            transport: transport,
            selectedAdapter: selected,
            preference: preference,
            supervisionState: supervisionState,
            linkState: linkState
        )
        statusKey = resolved.statusKey
        statusSymbol = resolved.statusSymbol
        statusTone = resolved.statusTone
    }

    /// プライマリースロットの状態表示・記号・色調を接続方式に応じて解決します。
    ///
    /// 責務: 非デモの BLE / Bluetooth Classic は共通の常駐監視・リンク状態へ、USB シリアルやデモ設定は表示なしへ振り分けます。
    private static func resolvePrimaryStatus(
        transport: OBDConnectionEndpoint.Transport,
        selectedAdapter: DiscoveredAdapter?,
        preference: DefaultAdapterPreference?,
        supervisionState: AdapterLinkSupervisionState,
        linkState: AdapterLinkState
    ) -> (statusKey: String?, statusSymbol: String?, statusTone: HomeConnectionStatus.Tone) {
        switch transport {
        case .bluetoothLowEnergy, .bluetoothClassic:
            if preference?.isDemoAdapter == true {
                return (nil, nil, .neutral)
            }
            return resolvePrimaryResidentStatus(
                transport: transport,
                selectedAdapter: selectedAdapter,
                preference: preference,
                supervisionState: supervisionState,
                linkState: linkState
            )
        case .serial:
            return (nil, nil, .neutral)
        }
    }

    /// プライマリーBluetoothアダプターの常駐監視・リンク状態を解決します。
    ///
    /// 責務: 監視が非待機なら監視状態を優先し、待機中なら常駐リンク状態（`ready`・探索・切断理由）を返します。
    private static func resolvePrimaryResidentStatus(
        transport: OBDConnectionEndpoint.Transport,
        selectedAdapter: DiscoveredAdapter?,
        preference: DefaultAdapterPreference?,
        supervisionState: AdapterLinkSupervisionState,
        linkState: AdapterLinkState
    ) -> (statusKey: String?, statusSymbol: String?, statusTone: HomeConnectionStatus.Tone) {
        let availability = DefaultAdapterAvailability(preference: preference, detectedAdapter: selectedAdapter)
        if supervisionState != .standby {
            let presentation = HomeConnectionStatus.standbyPresentation(
                for: supervisionState,
                availability: availability,
                linkState: linkState,
                connectionTransport: transport
            )
            return (presentation.statusKey, presentation.symbolName, presentation.tone)
        }
        if let linkPresentation = HomeConnectionStatus.linkPresentation(for: linkState) {
            return (linkPresentation.statusKey, linkPresentation.symbolName, linkPresentation.tone)
        }
        let fallback = HomeConnectionStatus.standbyPresentation(
            for: .standby,
            availability: availability,
            linkState: linkState,
            connectionTransport: transport
        )
        return (fallback.statusKey, fallback.symbolName, fallback.tone)
    }
}
