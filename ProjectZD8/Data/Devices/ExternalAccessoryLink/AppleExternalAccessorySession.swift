#if os(iOS)
@preconcurrency import ExternalAccessory
import Foundation
import ZD8Domain

/// 1件の `EASession` を `ExternalAccessorySessionPort` として包む薄いiOSアダプターです。
///
/// `IOSExternalAccessoryStreamLifecycle` を用いてMain RunLoopのcommon modeで入出力ストリームを開閉し、
/// `StreamDelegate` イベントを `ExternalAccessorySessionEvent` へ変換して通知します。
@MainActor
final class AppleExternalAccessorySession: NSObject, ExternalAccessorySessionPort, StreamDelegate {
    /// セッションイベントの通知先です。
    var eventHandler: (@MainActor (ExternalAccessorySessionEvent) -> Void)?

    /// 包んでいるExternalAccessoryセッションです。
    private var session: EASession?
    /// アクセサリーからの受信ストリームです。
    private var inputStream: InputStream?
    /// アクセサリーへの送信ストリームです。
    private var outputStream: OutputStream?
    /// Main RunLoop上の開閉を対称に行うライフサイクル補助です。
    private let streamLifecycle = IOSExternalAccessoryStreamLifecycle()
    /// 既にクローズ済みかどうかです。
    private var isClosed = false
    /// 入出力両方の開通を1回だけ通知したかどうかです。
    private var hasNotifiedOpened = false
    /// 入力ストリームが `.openCompleted` を受け取ったかどうかです。
    private var isInputOpen = false
    /// 出力ストリームが `.openCompleted` を受け取ったかどうかです。
    private var isOutputOpen = false

    /// 生成済み `EASession` を固定してセッションアダプターを構築します。
    ///
    /// 責務: `EASession` とその入出力ストリーム参照を保持します。
    /// - Parameter session: 接続済みアクセサリーに対して生成した `EASession`。
    init(session: EASession) {
        self.session = session
        inputStream = session.inputStream
        outputStream = session.outputStream
        super.init()
    }

    /// 破棄時に未クローズであればMain RunLoop登録・デリゲート・ストリームを解放します。
    isolated deinit {
        close()
    }

    /// 入出力ストリームをMain RunLoopへ登録して開きます。
    ///
    /// 責務: デリゲート設定後に `IOSExternalAccessoryStreamLifecycle` で両ストリームを開き、同期開通時も `.opened` を通知します。
    func open() {
        guard !isClosed else { return }
        guard let inputStream, let outputStream else {
            eventHandler?(.failed(errorDescription: "ExternalAccessory stream is unavailable."))
            return
        }
        inputStream.delegate = self
        outputStream.delegate = self
        streamLifecycle.open(inputStream: inputStream, outputStream: outputStream)
        notifyOpenedIfReady()
    }

    /// 入出力ストリームを同期的に閉じてデリゲート・RunLoop・セッションを解放します。
    ///
    /// 責務: ストリームの閉鎖・Main RunLoop解除・デリゲート解除・参照解放を即座に完了させます。
    func close() {
        guard !isClosed else { return }
        isClosed = true
        eventHandler = nil
        inputStream?.delegate = nil
        outputStream?.delegate = nil
        if let inputStream, let outputStream {
            streamLifecycle.close(inputStream: inputStream, outputStream: outputStream)
        } else {
            inputStream?.close()
            inputStream?.remove(from: .main, forMode: .common)
            outputStream?.close()
            outputStream?.remove(from: .main, forMode: .common)
        }
        inputStream = nil
        outputStream = nil
        session = nil
    }

    /// 出力ストリームへバイト列を書き込みます。
    ///
    /// 責務: クローズ済み時は `-1`、空きなし時は `0`、送信可能時は `OutputStream.write` の結果バイト数を返します。
    /// - Parameter data: 書き込むバイト列。
    /// - Returns: 書き込んだバイト数。空きなし時は `0`、失敗・クローズ時は `-1`。
    func write(_ data: Data) -> Int {
        guard !isClosed, let outputStream else { return -1 }
        guard !data.isEmpty else { return 0 }
        guard outputStream.hasSpaceAvailable else { return 0 }
        return data.withUnsafeBytes { rawBuffer -> Int in
            guard let baseAddress = rawBuffer.bindMemory(to: UInt8.self).baseAddress else {
                return 0
            }
            return outputStream.write(baseAddress, maxLength: data.count)
        }
    }

    /// Foundationストリームから届くイベントをセッションイベントへ変換します。
    ///
    /// 責務: 開通完了・受信可能・送信余地・エラー・終端の各イベントを順番通りに `eventHandler` へ通知します。
    /// - Parameters:
    ///   - aStream: 通知元のストリーム。
    ///   - eventCode: 発生したストリームイベント。
    func stream(_ aStream: Stream, handle eventCode: Stream.Event) {
        guard !isClosed else { return }
        guard aStream === inputStream || aStream === outputStream else { return }
        if eventCode.contains(.openCompleted) {
            handleOpenCompleted(for: aStream)
        }
        if eventCode.contains(.hasBytesAvailable) {
            handleBytesAvailable(from: aStream)
        }
        if eventCode.contains(.hasSpaceAvailable), aStream === outputStream {
            emit(.spaceAvailable)
        }
        if eventCode.contains(.errorOccurred) {
            emit(.failed(errorDescription: aStream.streamError?.localizedDescription))
            return
        }
        if eventCode.contains(.endEncountered) {
            emit(.ended)
        }
    }

    /// クローズされていない場合のみセッションイベントを上位へ通知します。
    ///
    /// 責務: 複合イベントやコールバック中の同期 `close()` 後に後続イベントが漏れるのを防ぎます。
    /// - Parameter event: 通知するセッションイベント。
    private func emit(_ event: ExternalAccessorySessionEvent) {
        guard !isClosed else { return }
        eventHandler?(event)
    }

    /// ストリームの開通完了を記録し、入出力双方が開いたら `.opened` を1回だけ通知します。
    ///
    /// 責務: 入力・出力それぞれの開通状態を更新して開通通知判定を呼びます。
    /// - Parameter stream: 開通が完了したストリーム。
    private func handleOpenCompleted(for stream: Stream) {
        if stream === inputStream {
            isInputOpen = true
        }
        if stream === outputStream {
            isOutputOpen = true
        }
        notifyOpenedIfReady()
    }

    /// 入出力双方が開通済みになった時点で `.opened` を1回だけ通知します。
    ///
    /// 責務: 二重通知を防ぎながら入出力両ストリームの開通を確認して `.opened` を発火します。
    private func notifyOpenedIfReady() {
        guard !isClosed, !hasNotifiedOpened, let inputStream, let outputStream else { return }
        let inputReady = isInputOpen || Self.isStreamOpen(inputStream.streamStatus)
        let outputReady = isOutputOpen || Self.isStreamOpen(outputStream.streamStatus)
        guard inputReady, outputReady else { return }
        hasNotifiedOpened = true
        eventHandler?(.opened)
    }

    /// 入力ストリームに溜まっている受信バイトをすべて読み取って通知します。
    ///
    /// 責務: 利用可能な受信バイトをまとめ読みして `.bytesReceived` へ渡し、負値の読取失敗は `.failed` を通知します。
    /// - Parameter stream: 受信通知が届いたストリーム。
    private func handleBytesAvailable(from stream: Stream) {
        guard !isClosed, let inputStream, stream === inputStream else { return }
        var buffer = [UInt8](repeating: 0, count: 1_024)
        var collected = Data()
        while inputStream.hasBytesAvailable {
            let bytesRead = inputStream.read(&buffer, maxLength: buffer.count)
            if bytesRead > 0 {
                collected.append(contentsOf: buffer.prefix(bytesRead))
                continue
            }
            if bytesRead < 0 {
                deliverCollectedBytesIfNeeded(collected)
                emit(.failed(errorDescription: inputStream.streamError?.localizedDescription))
                return
            }
            break
        }
        deliverCollectedBytesIfNeeded(collected)
    }

    /// 非空の受信バッファがあれば `.bytesReceived` を通知します。
    ///
    /// 責務: クローズ済みや空データでの不要通知を避けて受信バイトを届けます。
    /// - Parameter data: 読み取った受信バイト列。
    private func deliverCollectedBytesIfNeeded(_ data: Data) {
        guard !isClosed, !data.isEmpty else { return }
        eventHandler?(.bytesReceived(data))
    }

    /// ストリーム状態が開通済みかどうかを返します。
    ///
    /// 責務: Foundationのストリーム状態値を開通判定へ変換します。
    /// - Parameter status: 検証するストリーム状態。
    /// - Returns: `.open`・`.reading`・`.writing` なら `true`。
    private static func isStreamOpen(_ status: Stream.Status) -> Bool {
        switch status {
        case .open, .reading, .writing:
            true
        default:
            false
        }
    }
}
#endif
