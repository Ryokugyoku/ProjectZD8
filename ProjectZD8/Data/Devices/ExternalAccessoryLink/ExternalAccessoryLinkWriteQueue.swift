#if os(iOS) || os(macOS)
import Foundation

/// `ready` のExternalAccessoryセッションへの書き込みを呼び出し順に送り、送信可能通知と停滞タイムアウトを制御します。
///
/// `OutputStream` 相当の `write(_:)` が `0` を返した場合は `.spaceAvailable` 通知まで待機し、
/// 進まないまま期限を超えた場合は全待機中ジョブを `AdapterLinkWriteError.timedOut` で終了して `writeDidTimeOut` を通知します。
@MainActor
final class ExternalAccessoryLinkWriteQueue {
    /// 1回の `write` 呼び出しに対応する送信待ちです。
    private struct Job {
        /// 再入前後で先頭ジョブが入れ替わっていないかを判定する識別子です。
        let id: UInt64
        /// 送信する全体のバイト列です。
        let data: Data
        /// 次に書き込む先頭オフセットです。
        var offset = 0
        /// 呼び出し元へ結果を返す継続です。
        let continuation: CheckedContinuation<Void, any Error>
    }

    /// 現在の書き込み先セッションです。`nil` の間は書き込みを受け付けません。
    private var session: (any ExternalAccessorySessionPort)?
    /// 呼び出し順の送信待ちです。
    private var jobs: [Job] = []
    /// ジョブへ割り当てる単調増加の識別子カウンタです。
    private var nextJobID: UInt64 = 0
    /// 送信待ちが進まないまま待つ上限時間です。
    private let completionTimeout: Duration
    /// 送信待ちが進まない時間の期限です。オープン期限とは別のインスタンスです。
    private let stallDeadline: BLEAdapterLinkDeadline

    /// 送信待ちが期限内に進まず全件をタイムアウトで終えた後に呼ばれる処理です。リンク障害として扱うために使います。
    var writeDidTimeOut: (@MainActor () -> Void)?

    /// 期限と待機手段を固定して生成します。
    ///
    /// 責務: 送信停滞の上限時間と、その期限を待機するタイマー境界を保持します。
    /// - Parameters:
    ///   - completionTimeout: 送信待ちが進まないまま待つ上限。既定は `BLEAdapterLinkLimits.standardWriteCompletionTimeout`。
    ///   - sleep: 期限待ちに使う待機処理。既定はサスペンド耐性待機。テストは実時間を待たない実装を渡します。
    init(
        completionTimeout: Duration = BLEAdapterLinkLimits.standardWriteCompletionTimeout,
        sleep: @escaping BLEAdapterLinkDeadline.Sleep = { try await BLEAdapterLinkMonotonicSleeper().sleep(for: $0) }
    ) {
        self.completionTimeout = completionTimeout
        stallDeadline = BLEAdapterLinkDeadline(sleep: sleep)
    }

    /// 書き込みを受け付ける状態かどうかです。
    var isActive: Bool { session != nil }

    /// 書き込み先セッションを設定して受け付けを始めます。
    ///
    /// 責務: `ready` になったセッションを書き込み先として有効化します。
    /// - Parameter session: 有効化するセッション。
    func activate(_ session: any ExternalAccessorySessionPort) {
        stallDeadline.cancel()
        self.session = session
    }

    /// 1件のバイト列を送信待ちに加え、全バイトを書き込み終えるまで待ちます。
    ///
    /// 責務: 呼び出し順を保って送信待ちを追加し、書き込み完了またはエラーまで待機します。
    /// - Parameter data: 送信するバイト列。
    /// - Throws: 未有効化時は `AdapterLinkWriteError.notReady`、失敗・タイムアウト・停止時は対応するエラー。
    func enqueue(_ data: Data) async throws {
        guard session != nil else { throw AdapterLinkWriteError.notReady }
        guard !data.isEmpty else { return }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            nextJobID &+= 1
            jobs.append(Job(id: nextJobID, data: data, continuation: continuation))
            advance()
        }
    }

    /// 出力ストリームの送信可能通知を反映します。
    ///
    /// 責務: 書き込み余地待ちで止まっていた送信ジョブの書き込みを再開します。
    func handleReadyToSend() {
        advance()
    }

    /// 受け付けを止め、全ての送信待ちを指定エラーで終えます。
    ///
    /// 責務: 書き込み先セッションを外し、待機中の全呼び出しを指定エラーで即座に完了させます。
    /// - Parameter error: 呼び出し元へ返すエラー。
    func failAll(with error: AdapterLinkWriteError) {
        stallDeadline.cancel()
        session = nil
        let pending = jobs
        jobs.removeAll()
        pending.forEach { $0.continuation.resume(throwing: error) }
    }

    /// 送れるだけ送り、送信待ちが残る間だけ進まない時間の期限を設定します。
    ///
    /// 責務: 送信を進め、残りが無ければ期限を解除し、進んだ時か未設定時のみ停滞期限を設定します。
    private func advance() {
        let progressed = pump()
        guard session != nil, !jobs.isEmpty else {
            stallDeadline.cancel()
            return
        }
        guard progressed || !stallDeadline.isArmed else { return }
        stallDeadline.arm(after: completionTimeout) { [weak self] in
            self?.handleStallDeadlineExpired()
        }
    }

    /// 送信待ちが期限内に進まなかったことを反映します。
    ///
    /// 責務: 全送信待ちを `timedOut` で終了して受け付けを止め、リンク障害として通知します。
    private func handleStallDeadlineExpired() {
        guard session != nil, !jobs.isEmpty else { return }
        failAll(with: .timedOut)
        writeDidTimeOut?()
    }

    /// 送れるだけのバイト列を先頭の送信待ちから順に書き込みます。
    ///
    /// 責務: セッションの書き込み余地がある間だけ残バイトを書き進め、完了または失敗した先頭ジョブを確定させます。
    /// - Returns: 1バイト以上の書き込みまたはジョブの確定が進んだなら `true`。
    @discardableResult
    private func pump() -> Bool {
        var progressed = false
        while let session, !jobs.isEmpty {
            let headJobID = jobs[0].id
            let currentOffset = jobs[0].offset
            let totalCount = jobs[0].data.count
            guard currentOffset < totalCount else {
                jobs.removeFirst().continuation.resume()
                progressed = true
                continue
            }
            let remaining = jobs[0].data.subdata(in: currentOffset..<totalCount)
            let written = session.write(remaining)
            guard self.session === session, !jobs.isEmpty, jobs[0].id == headJobID else {
                return progressed
            }
            if written < 0 {
                jobs.removeFirst().continuation.resume(
                    throwing: AdapterLinkWriteError.writeFailed(description: "ExternalAccessory output stream write failed.")
                )
                progressed = true
                continue
            }
            if written == 0 {
                return progressed
            }
            jobs[0].offset += min(written, remaining.count)
            progressed = true
            if jobs[0].offset >= totalCount {
                jobs.removeFirst().continuation.resume()
            }
        }
        return progressed
    }
}
#endif
