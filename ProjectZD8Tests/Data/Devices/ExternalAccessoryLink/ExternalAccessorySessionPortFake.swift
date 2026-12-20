#if os(iOS) || os(macOS)
import Foundation
@testable import ProjectZD8

/// `ExternalAccessorySessionPort` のテスト用フェイクです。
@MainActor
final class ExternalAccessorySessionPortFake: ExternalAccessorySessionPort {
    /// ストリームイベントの通知先です。
    var eventHandler: (@MainActor (ExternalAccessorySessionEvent) -> Void)?

    /// `open()` が呼ばれた回数です。
    private(set) var openCount = 0

    /// `close()` が呼ばれた回数です。
    private(set) var closeCount = 0

    /// `write(_:)` へ渡されたバイト列一覧です。
    private(set) var writeCalls: [Data] = []

    /// `write(_:)` の返り値を決めるハンドラです。未設定時は全バイト書き込み成功を返します。
    var writeHandler: (@MainActor (Data) -> Int)?

    /// `open()` 呼び出し時に実行する任意のフックです。
    var onOpen: (@MainActor (ExternalAccessorySessionPortFake) -> Void)?

    /// 入出力ストリームの開始を記録します。
    ///
    /// 責務: `open()` 呼び出し回数を記録し、必要に応じて同期フックを実行します。
    func open() {
        openCount += 1
        onOpen?(self)
    }

    /// 入出力ストリームの終了を記録します。
    ///
    /// 責務: `close()` 呼び出し回数を記録します。
    func close() {
        closeCount += 1
    }

    /// 出力ストリームへの書き込みを模します。
    ///
    /// 責務: 渡されたバイト列を記録し、ハンドラ結果または全バイト長を返します。
    /// - Parameter data: 書き込むバイト列。
    /// - Returns: 書き込めたバイト数、0、または負値。
    func write(_ data: Data) -> Int {
        writeCalls.append(data)
        if let writeHandler {
            return writeHandler(data)
        }
        return data.count
    }

    /// テストからセッションイベントを送信します。
    ///
    /// 責務: 設定された `eventHandler` へ指定イベントを届けます。
    /// - Parameter event: 送信するイベント。
    func emit(_ event: ExternalAccessorySessionEvent) {
        eventHandler?(event)
    }
}
#endif
