import Foundation
import ZD8Domain

/// 監視の遷移を決めるときに参照する、状態以外の現在の条件です。
nonisolated struct AdapterLinkSupervisionConditions: Equatable, Sendable {
    /// 監視が `start()` 済みで `stop()` されていないかどうかです。
    let isSupervisionStarted: Bool

    /// ユーザーがサインイン済みかどうかです。
    let isSignedIn: Bool

    /// 現在保存されている既定アダプター設定です。未設定の場合は `nil` です。
    let defaultAdapterPreference: DefaultAdapterPreference?

    /// 常駐リンクを開始したときの接続対象設定です。リンクを開始していない場合は `nil` です。
    let linkPreference: DefaultAdapterPreference?

    /// このイベントを処理する直前に把握していたリンク状態です。
    let linkState: AdapterLinkState

    /// このイベントを処理する時点の現在時刻です。
    let now: Date

    /// 常駐リンク以外の経路(手動接続)がアダプターを使っている最中かどうかです。`true` の間は初期化・車両確認を始めません。
    let isExternalAdapterUseActive: Bool

    /// アプリが前面にいるかどうかです。前面にいる間は、窓切れを理由に車両確認を休止しません。
    let isForeground: Bool

    /// 最後に車両確認(見張りの確認を含む)を送った時刻です(単調時計基準)。続けて送っていなければ `nil` です。
    ///
    /// 確認の結果がこの時刻から最短間隔より早く返った場合に、残り時間だけ待つために使います。
    let lastVehicleConfirmationSentAt: Date?

    /// 有効期限内の「記録開始の意思」(検知待ち以外で届いた[記録開始]の選択)を保持しているかどうかです。
    ///
    /// `true` の間に車両の検知が完了したら、自動記録がオフでも検知通知を出し直さずに記録を始めます。
    let hasValidRecordingIntent: Bool

    /// 手動接続がアダプターを使い終えた際の記録終了理由です。`externalAdapterUseEnded` 以外のイベントや未指定時は `nil` です。
    let externalAdapterUseEndReason: ConnectionSessionEndReason?

    /// 手動接続で使用していたOBD接続終端です。`externalAdapterUseEnded` で同一アダプター照合を行う際に参照します。
    let externalAdapterUseEndpoint: OBDConnectionEndpoint?

    /// 常駐リンクが手動接続との競合回避のために現在一時休止中かどうかです。
    let isLinkSuspendedForExternalUse: Bool

    /// 遷移の参照条件を固定して生成します。
    ///
    /// 責務: 1件のイベント処理で参照する条件を不変値へまとめます。
    /// - Parameters:
    ///   - isSupervisionStarted: 監視が開始済みか。
    ///   - isSignedIn: サインイン済みか。
    ///   - defaultAdapterPreference: 保存済みの既定アダプター設定。
    ///   - linkPreference: リンクを開始したときの接続対象設定。
    ///   - linkState: 処理直前に把握していたリンク状態。
    ///   - now: 現在時刻。
    ///   - isExternalAdapterUseActive: 手動接続がアダプターを使っている最中か。既定は `false`。
    ///   - isForeground: アプリが前面にいるか。既定は `false`。
    ///   - lastVehicleConfirmationSentAt: 最後に車両確認を送った時刻。既定は `nil`。
    ///   - hasValidRecordingIntent: 有効期限内の記録開始の意思を保持しているか。既定は `false`。
    ///   - externalAdapterUseEndReason: 手動接続終了時の記録終了理由。既定は `nil`。
    ///   - externalAdapterUseEndpoint: 手動接続で使用していたOBD接続終端。既定は `nil`。
    ///   - isLinkSuspendedForExternalUse: 常駐リンクが手動接続のため一時休止中か。既定は `false`。
    init(
        isSupervisionStarted: Bool,
        isSignedIn: Bool,
        defaultAdapterPreference: DefaultAdapterPreference?,
        linkPreference: DefaultAdapterPreference?,
        linkState: AdapterLinkState,
        now: Date,
        isExternalAdapterUseActive: Bool = false,
        isForeground: Bool = false,
        lastVehicleConfirmationSentAt: Date? = nil,
        hasValidRecordingIntent: Bool = false,
        externalAdapterUseEndReason: ConnectionSessionEndReason? = nil,
        externalAdapterUseEndpoint: OBDConnectionEndpoint? = nil,
        isLinkSuspendedForExternalUse: Bool = false
    ) {
        self.isSupervisionStarted = isSupervisionStarted
        self.isSignedIn = isSignedIn
        self.defaultAdapterPreference = defaultAdapterPreference
        self.linkPreference = linkPreference
        self.linkState = linkState
        self.now = now
        self.isExternalAdapterUseActive = isExternalAdapterUseActive
        self.isForeground = isForeground
        self.lastVehicleConfirmationSentAt = lastVehicleConfirmationSentAt
        self.hasValidRecordingIntent = hasValidRecordingIntent
        self.externalAdapterUseEndReason = externalAdapterUseEndReason
        self.externalAdapterUseEndpoint = externalAdapterUseEndpoint
        self.isLinkSuspendedForExternalUse = isLinkSuspendedForExternalUse
    }

    /// 稼働条件を満たす場合にリンクの接続対象とすべき既定アダプター設定です。
    ///
    /// 責務: 「開始済み・サインイン済み・既定アダプターが非デモのBLEまたはBluetooth Classic」の条件を判定します。
    /// 満たさない場合は `nil` です。
    var operatingPreference: DefaultAdapterPreference? {
        guard isSupervisionStarted, isSignedIn,
              let defaultAdapterPreference,
              defaultAdapterPreference.connectionTransport == .bluetoothLowEnergy
                  || defaultAdapterPreference.connectionTransport == .bluetoothClassic,
              !defaultAdapterPreference.isDemoAdapter else {
            return nil
        }
        return defaultAdapterPreference
    }

    /// 稼働中のリンクが `ready` で、監視から初期化を始められるかどうかです。
    ///
    /// 責務: リンク開始済みかつ直前のリンク状態が `ready` であることを判定します。
    var isLinkReady: Bool {
        linkPreference != nil && linkState == .ready
    }

    /// 監視が初期化・車両確認・その予約を始めてよいかどうかです。
    ///
    /// 責務: リンクが `ready` で、手動接続がアダプターを使っていないことを判定します。
    var canStartAdapterWork: Bool {
        isLinkReady && !isExternalAdapterUseActive
    }

    /// 手動接続終了を常駐リンク対象アダプターでのユーザー切断とみなして抑止・見張りへ移すべきかどうかです。
    ///
    /// 責務: 終了理由が `.userDisconnected` かつ使用終端が常駐リンクの接続対象と同一アダプターであることを検証します。
    var shouldHoldAfterExternalUserStop: Bool {
        guard externalAdapterUseEndReason == .userDisconnected,
              let linkPreference,
              let externalAdapterUseEndpoint else {
            return false
        }
        return linkPreference.matches(externalAdapterUseEndpoint)
    }

    /// 再試行上限超過の `.terminal` からイベント駆動トリガーで再開始すべき既定アダプター設定です。
    ///
    /// 責務: 状態が `.retryLimitExceeded`、手動接続非使用中、かつ稼働対象Bluetooth設定が有効である場合のみ接続対象を返します。
    var recoverableTerminalTargetPreference: DefaultAdapterPreference? {
        guard linkState.isRecoverableTerminal,
              !isExternalAdapterUseActive,
              let targetPreference = operatingPreference else {
            return nil
        }
        return targetPreference
    }

    /// 手動接続開始時に常駐リンクを一時休止すべきかどうかです。
    ///
    /// 責務: 常駐リンクが開始済みかつ `.idle`・`.ready`・恒久終端(`.unknownUARTProfile`/`.invalidIdentifier`)以外の
    /// 進行中または回復可能な非 `.ready` 状態であるかを判定します。
    var shouldSuspendLinkForExternalUse: Bool {
        guard linkPreference != nil else { return false }
        switch linkState {
        case .awaitingPeripheral, .connecting, .discovering:
            return true
        case let .disconnected(reason):
            return reason != .unknownUARTProfile && reason != .invalidIdentifier
        case .idle, .ready:
            return false
        }
    }

    /// 手動接続終了時に一時休止していた常駐リンクを再開すべきかどうかです。
    ///
    /// 責務: 常駐リンクが手動接続のため休止中であり、かつ稼働条件と接続対象設定が有効な場合のみ再開を許可します。
    var shouldResumeLinkAfterExternalUse: Bool {
        isLinkSuspendedForExternalUse
            && !isExternalAdapterUseActive
            && linkPreference != nil
            && operatingPreference != nil
    }
}
