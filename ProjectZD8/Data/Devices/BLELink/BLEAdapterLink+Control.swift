#if os(iOS) || os(macOS)
import Foundation

/// 常駐BLEリンクの前面・背面切替および手動接続との競合回避制御を実装します。
extension BLEAdapterLink {
    /// アプリの前面・背面状態を受け取り、スキャン条件を切り替えたり OS キャッシュ再照合を行います。
    ///
    /// 責務: 同値変更を無視した上で状態を保持し、`poweredOn` かつスキャン中であれば一度スキャンを止めて再解決・再スキャンします。
    /// - Parameter isForeground: 前面なら `true`、背面なら `false`。
    func setForeground(_ isForeground: Bool) {
        guard self.isForeground != isForeground else { return }
        self.isForeground = isForeground
        guard central.powerState == .poweredOn, phase == .scanning else { return }
        central.stopScan()
        beginConnectionProcedure()
    }

    /// 手動接続との `CBCentralManager` 競合を避けるため、非 `ready` で進行中または回復可能なリンクを一時休止します。
    ///
    /// 責務: `.idle`・`.ready`・恒久終端を除く状態でのみ接続手順を停止し、`activePreference` を保持したまま休止状態へ移します。
    func suspendForExternalUse() {
        guard !isSuspendedForExternalUse,
              activePreference != nil,
              targetIdentifier != nil,
              Self.canSuspendForExternalUse(state: state) else { return }
        isSuspendedForExternalUse = true
        tearDownActivity(writeError: .stopped)
        phase = .inactive
        transition(to: .idle)
    }

    /// 手動接続の使用終了後に一時休止していたリンクを再開します。
    ///
    /// 責務: 休止中でかつ有効な対象設定が残っていれば、その設定で常駐リンクを再開始します。
    func resumeFromExternalUse() {
        guard isSuspendedForExternalUse else { return }
        guard let preference = activePreference else {
            isSuspendedForExternalUse = false
            return
        }
        start(preference: preference)
    }

    /// 指定のリンク状態が手動接続による一時休止の対象となるかを返します。
    ///
    /// 責務: 未開始(`.idle`)・共有利用可能(`.ready`)・恒久終端(`.unknownUARTProfile`/`.invalidIdentifier`)を除外します。
    /// - Parameter state: 現在のリンク状態。
    /// - Returns: 一時休止可能なら `true`。
    private static func canSuspendForExternalUse(state: AdapterLinkState) -> Bool {
        switch state {
        case .awaitingPeripheral, .connecting, .discovering:
            true
        case let .disconnected(reason):
            reason != .unknownUARTProfile && reason != .invalidIdentifier
        case .idle, .ready:
            false
        }
    }
}
#endif
