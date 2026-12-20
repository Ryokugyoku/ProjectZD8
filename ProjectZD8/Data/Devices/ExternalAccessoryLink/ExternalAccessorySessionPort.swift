#if os(iOS) || os(macOS)
import Foundation

/// ExternalAccessoryの入出力セッションを具象 `EASession` 型なしで表す境界です。
@MainActor
protocol ExternalAccessorySessionPort: AnyObject {
    /// セッションから届くストリームイベントの通知先です。
    var eventHandler: (@MainActor (ExternalAccessorySessionEvent) -> Void)? { get set }

    /// 入出力ストリームをMain RunLoopへ登録して開きます。
    ///
    /// 責務: ストリームの開閉イベントと送受信を受け取れる状態へ移行します。
    func open()

    /// 入出力ストリームを同期的に閉じてRunLoop・デリゲート・セッションを解放します。
    ///
    /// 責務: 呼び出し時点でセッションに紐づくOS資源を即座に破棄し、以後のイベント通知を止めます。
    func close()

    /// 出力ストリームへバイト列を書き込みます。
    ///
    /// 責務: `OutputStream.write` 相当の契約で書き込めたバイト数（空きなし時は `0`、エラー時は `-1` 以下）を返します。
    /// - Parameter data: 書き込むバイト列。
    /// - Returns: 書き込めたバイト数。バッファ満杯時は `0`、失敗時は負値。
    func write(_ data: Data) -> Int
}
#endif
