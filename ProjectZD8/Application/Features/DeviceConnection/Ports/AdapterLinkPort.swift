import Foundation

/// 登録済みアダプターへ保留中の接続要求を出し続け、送受信を提供する常駐リンクの能力です。
@MainActor
protocol AdapterLinkPort: AnyObject {
    /// 現在のリンク状態です。
    var state: AdapterLinkState { get }

    /// リンク状態が変化したときに新しい状態を受け取る処理です。
    var stateDidChange: (@MainActor (AdapterLinkState) -> Void)? { get set }

    /// アダプターから受信したバイトを届いた順にそのまま受け取る処理です。
    var dataDidReceive: (@MainActor (Data) -> Void)? { get set }

    /// 手動接続との競合回避のために現在一時休止中かどうかです。
    var isSuspendedForExternalUse: Bool { get }

    /// 指定された登録済みアダプターへのリンクを開始します。
    ///
    /// 責務: 1件の登録済みアダプター識別情報を常駐リンクの接続対象へ固定して接続手順を始めます。
    /// - Parameter preference: 接続対象の登録済みアダプター設定。
    /// - Side Effects: Bluetoothの取得・スキャン・接続要求を開始します。
    func start(preference: DefaultAdapterPreference)

    /// 現在のリンクを停止して `idle` へ戻します。
    ///
    /// 責務: スキャン・接続要求・待機・書き込み待ちを破棄してリンクを未開始状態へ戻します。
    /// - Side Effects: 接続をキャンセルし、待機中の `write(_:)` を `AdapterLinkWriteError.stopped` で終了させます。
    func stop()

    /// アプリが前面にいるかどうかを常駐リンクへ伝えます。
    ///
    /// 責務: 前面・背面に応じたスキャン条件（全広告／Service限定）および再照合へ切り替えます。
    /// - Parameter isForeground: 前面なら `true`、背面なら `false`。
    func setForeground(_ isForeground: Bool)

    /// 手動接続が別経路の `CBCentralManager` を使う間、非 `ready` のリンクを一時休止します。
    ///
    /// 責務: 進行中または回復可能な非 `ready` 状態でのスキャン・接続要求を止め、後で再開できるようにします。
    func suspendForExternalUse()

    /// 手動接続の使用終了後に一時休止していたリンクを再開します。
    ///
    /// 責務: `suspendForExternalUse()` で休止中だった場合のみ保持している設定でリンクを再開始します。
    func resumeFromExternalUse()

    /// アダプターへバイト列を送信します。
    ///
    /// 責務: 1件のバイト列を呼び出し順を保ってアダプターへ書き込みます。
    /// - Parameter data: 送信するバイト列。
    /// - Throws: `ready` でない場合や完了前に切断・停止した場合の `AdapterLinkWriteError`。
    func write(_ data: Data) async throws
}
