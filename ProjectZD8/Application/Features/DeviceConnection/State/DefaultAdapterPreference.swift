import Foundation
import ZD8Domain

/// 次回以降に優先するアダプターの永続化可能な識別情報です。
struct DefaultAdapterPreference: Equatable, Sendable {
    /// 探索結果間で同じ候補を識別する安定識別子です。
    let adapterID: String

    /// デフォルト候補を探索する物理接続方式です。
    let transportMode: AdapterTransportMode

    /// 接続開始時に使用する物理終端の種類です。
    let connectionTransport: OBDConnectionEndpoint.Transport

    /// 設定済み候補として表示する名称です。
    let displayName: String

    /// システムが候補へ割り当てた識別子です。
    let systemIdentifier: String

    /// 検出済み候補からデフォルト設定を生成します。
    ///
    /// 責務: 1件の検出結果を次回探索で照合できるデフォルト設定へ変換します。
    /// - Parameter adapter: ユーザーがデフォルトとして確定した検出済み候補。
    init(adapter: DiscoveredAdapter) {
        adapterID = adapter.id
        transportMode = adapter.transportMode
        connectionTransport = adapter.connectionTransport
        displayName = adapter.displayName
        systemIdentifier = adapter.systemIdentifier
    }

    /// 永続化済みの各値からデフォルト設定を復元します。
    ///
    /// 責務: 保存境界から読み込んだ識別情報をデフォルト設定へまとめます。
    /// - Parameters:
    ///   - adapterID: 探索結果間で同じ候補を識別する安定識別子。
    ///   - transportMode: デフォルト候補を探索する物理接続方式。
    ///   - connectionTransport: 接続開始時に使用する物理終端の種類。
    ///   - displayName: 設定済み候補として表示する名称。
    ///   - systemIdentifier: システムが候補へ割り当てた識別子。
    init(
        adapterID: String,
        transportMode: AdapterTransportMode,
        connectionTransport: OBDConnectionEndpoint.Transport? = nil,
        displayName: String,
        systemIdentifier: String
    ) {
        self.adapterID = adapterID
        self.transportMode = transportMode
        self.connectionTransport = connectionTransport
            ?? (transportMode == .usb ? .serial : .bluetoothLowEnergy)
        self.displayName = displayName
        self.systemIdentifier = systemIdentifier
    }

    /// このアダプター設定が物理通信を行わない予約済みデモアダプターを表すかどうかです。
    ///
    /// 責務: システム識別子が予約済みデモ識別子規則に一致するかを判定します。
    nonisolated var isDemoAdapter: Bool {
        DemoOBDAdapterIdentifierPolicy.isDemoSystemIdentifier(systemIdentifier)
    }

    /// 検出済み候補がこのデフォルト設定と一致するかを返します。
    ///
    /// 責務: 1件の検出結果を保存済みの安定識別情報と照合します。
    /// - Parameter adapter: 照合対象の検出済み候補。
    /// - Returns: 同じ接続方式かつ同じ安定識別子を持つ場合は `true`。
    nonisolated func matches(_ adapter: DiscoveredAdapter) -> Bool {
        transportMode == adapter.transportMode
            && adapterID == adapter.id
            && systemIdentifier == adapter.systemIdentifier
    }

    /// 接続終端がこのデフォルト設定の物理アダプターと同一であるかを判定します。
    ///
    /// 責務: 接続方式とシステム識別子を大文字小文字を区別せずに照合し、同一の物理アダプターかを判定します。
    /// - Parameter endpoint: 照合対象のOBD接続終端。
    /// - Returns: 同じ接続方式かつ非空のシステム識別子が一致する場合は `true`。
    nonisolated func matches(_ endpoint: OBDConnectionEndpoint) -> Bool {
        guard connectionTransport == endpoint.transport else { return false }
        let lhs = systemIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let rhs = endpoint.systemIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lhs.isEmpty, !rhs.isEmpty else { return false }
        return lhs.caseInsensitiveCompare(rhs) == .orderedSame
    }
}
