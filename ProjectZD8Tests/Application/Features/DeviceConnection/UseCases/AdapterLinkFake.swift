import Foundation
@testable import ProjectZD8

/// 常駐リンクの fake です。開始・停止の呼び出しを記録し、状態の変化をテストから流します。
///
/// 本番の `BLEAdapterLink` と同じく、`stop()` は状態が変わる場合に `idle` への変化を同期で通知します。
@MainActor
final class AdapterLinkFake: AdapterLinkPort {
    /// 現在のリンク状態です。
    private(set) var state: AdapterLinkState = .idle

    /// リンク状態が変化したときに新しい状態を受け取る処理です。
    var stateDidChange: (@MainActor (AdapterLinkState) -> Void)?

    /// 受信したバイトを受け取る処理です(監視では使いません)。
    var dataDidReceive: (@MainActor (Data) -> Void)?

    /// 手動接続との競合回避のために現在一時休止中かどうかです。
    private(set) var isSuspendedForExternalUse = false

    /// `start(preference:)` に渡された設定です(呼び出し順)。
    private(set) var startedPreferences: [DefaultAdapterPreference] = []

    /// `stop()` が呼ばれた回数です。
    private(set) var stopCount = 0

    /// `setForeground(_:)` に渡された履歴です。
    private(set) var foregroundStates: [Bool] = []

    /// `suspendForExternalUse()` が呼ばれた回数です。
    private(set) var suspendCount = 0

    /// `resumeFromExternalUse()` が呼ばれた回数です。
    private(set) var resumeCount = 0

    /// 開始・停止の呼び出し順の記録です。
    private(set) var calls: [String] = []

    /// リンクの開始を記録します。状態はテストが `emit(_:)` で進めます。
    ///
    /// 責務: 開始の引数と順序を記録します。
    /// - Parameter preference: 接続対象の設定。
    func start(preference: DefaultAdapterPreference) {
        isSuspendedForExternalUse = false
        startedPreferences.append(preference)
        calls.append("start:\(preference.adapterID)")
    }

    /// リンクの停止を記録し、`idle` へ戻します。
    ///
    /// 責務: 停止回数と順序を記録し、状態が変わる場合は `idle` への変化を通知します。
    func stop() {
        isSuspendedForExternalUse = false
        stopCount += 1
        calls.append("stop")
        guard state != .idle else { return }
        emit(.idle)
    }

    /// 前面・背面状態の通知を記録します。
    ///
    /// 責務: 渡された前面フラグを記録します。
    /// - Parameter isForeground: 前面なら `true`。
    func setForeground(_ isForeground: Bool) {
        foregroundStates.append(isForeground)
        calls.append("foreground:\(isForeground)")
    }

    /// 非 `ready` リンクの一時休止を記録します。
    ///
    /// 責務: 休止可能状態なら休止フラグを立てて `.idle` を通知します。
    func suspendForExternalUse() {
        suspendCount += 1
        calls.append("suspend")
        guard !isSuspendedForExternalUse, Self.canSuspend(state) else { return }
        isSuspendedForExternalUse = true
        emit(.idle)
    }

    /// 休止していたリンクの再開を記録します。
    ///
    /// 責務: 休止中であれば最後の設定で再開始します。
    func resumeFromExternalUse() {
        resumeCount += 1
        calls.append("resume")
        guard isSuspendedForExternalUse else { return }
        isSuspendedForExternalUse = false
        if let lastPreference = startedPreferences.last {
            start(preference: lastPreference)
        }
    }

    /// 休止対象の状態かどうかを判定します。
    private static func canSuspend(_ state: AdapterLinkState) -> Bool {
        switch state {
        case .awaitingPeripheral, .connecting, .discovering:
            true
        case let .disconnected(reason):
            reason != .unknownUARTProfile && reason != .invalidIdentifier
        case .idle, .ready:
            false
        }
    }

    /// 書き込みは監視では使わないため、常に `notReady` で失敗します。
    ///
    /// 責務: 監視が書き込みへ依存していないことを前提に、呼ばれても成功を装いません。
    /// - Parameter data: 送信するバイト列。
    func write(_ data: Data) async throws {
        throw AdapterLinkWriteError.notReady
    }

    /// リンク状態を変えて通知します。同じ状態でも通知します(再通知の検証用)。
    ///
    /// 責務: テストが指定したリンク状態を現在値にし、受け口へ渡します。
    /// - Parameter newState: 新しいリンク状態。
    func emit(_ newState: AdapterLinkState) {
        state = newState
        stateDidChange?(newState)
    }
}
