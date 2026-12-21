import Foundation
import ZD8Domain

/// 接続終端に対して、常駐リンク上のトランスポートを使うか従来のトランスポートを使うかを決める純粋な方針です。
nonisolated struct AdapterLinkTransportSelectionPolicy: Sendable {
    /// 常駐リンク上のトランスポートを使うかどうかを判定します。
    ///
    /// 責務: 終端が常駐対象（BLEまたはBluetooth Classic）で、識別子が一致し、リンクが `ready` の時だけ常駐リンクを使うと判定します。
    /// - Parameters:
    ///   - endpoint: 接続しようとしている終端。
    ///   - linkTargetSystemIdentifier: 常駐リンクの接続対象のシステム識別子。開始されていなければ `nil`。
    ///   - linkState: 常駐リンクの現在の状態。
    /// - Returns: 常駐リンク上のトランスポートを使うなら `true`。
    func usesResidentLink(
        for endpoint: OBDConnectionEndpoint,
        linkTargetSystemIdentifier: String?,
        linkState: AdapterLinkState
    ) -> Bool {
        guard linkState == .ready, let linkTargetSystemIdentifier else { return false }
        switch endpoint.transport {
        case .bluetoothLowEnergy:
            guard let targetUUID = UUID(uuidString: linkTargetSystemIdentifier),
                  let endpointUUID = UUID(uuidString: endpoint.systemIdentifier) else {
                return false
            }
            return endpointUUID == targetUUID
        case .bluetoothClassic:
            let trimmedTarget = linkTargetSystemIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedEndpoint = endpoint.systemIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedTarget.isEmpty, !trimmedEndpoint.isEmpty else { return false }
            return trimmedEndpoint == trimmedTarget
        case .serial:
            return false
        }
    }

    /// 常駐リンクだけを使うべきかどうかを踏まえて、使うトランスポートを判定します。
    ///
    /// 責務: 常駐リンクを使える時は常駐リンク、常駐リンクで始めた記録の対象終端（BLE/Classic）で常駐リンクを使えない時は接続しない、
    /// それ以外（常駐リンクで始めた記録でない・対象外のシリアル終端）は従来のトランスポートと判定します。
    /// - Parameters:
    ///   - endpoint: 接続しようとしている終端。
    ///   - linkTargetSystemIdentifier: 常駐リンクの接続対象のシステム識別子。開始されていなければ `nil`。
    ///   - linkState: 常駐リンクの現在の状態。
    ///   - requiresResidentLink: 常駐リンクで始めた記録の取得で、常駐リンクだけを使うべきなら `true`。
    /// - Returns: 判定結果。
    func selection(
        for endpoint: OBDConnectionEndpoint,
        linkTargetSystemIdentifier: String?,
        linkState: AdapterLinkState,
        requiresResidentLink: Bool
    ) -> AdapterLinkTransportSelection {
        if usesResidentLink(
            for: endpoint,
            linkTargetSystemIdentifier: linkTargetSystemIdentifier,
            linkState: linkState
        ) {
            return .residentLink
        }
        guard requiresResidentLink,
              endpoint.transport == .bluetoothLowEnergy || endpoint.transport == .bluetoothClassic else {
            return .fallback
        }
        return .residentLinkUnavailable
    }
}
