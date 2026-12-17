/// 登録済みアダプターとの常駐リンクが現在どの段階にあるかを表します。
nonisolated enum AdapterLinkState: Equatable, Sendable {
    /// リンクが開始されていない、またはBluetooth状態の確定を待っています。
    case idle

    /// 登録済みアダプターの広告を待っています。
    case awaitingPeripheral

    /// 登録済みアダプターへの保留中の接続要求を出しています。
    case connecting

    /// 接続後にUARTのServiceとCharacteristicを探索し、Notifyを有効化しています。
    case discovering

    /// Notify有効化の完了を確認し、送受信できる状態です。
    case ready

    /// リンクが切断されています。理由が終端かどうかは `AdapterLinkDisconnectReason.isTerminal` で判定します。
    case disconnected(AdapterLinkDisconnectReason)

    /// 再試行上限超過により一時停止しており、回復トリガーで再開始できる状態かどうかです。
    ///
    /// 責務: 切断理由が一時的な終端（`retryLimitExceeded`）であるかを判定します。
    var isRecoverableTerminal: Bool {
        guard case let .disconnected(reason) = self else { return false }
        return reason.isRecoverableAfterRetryLimit
    }
}
