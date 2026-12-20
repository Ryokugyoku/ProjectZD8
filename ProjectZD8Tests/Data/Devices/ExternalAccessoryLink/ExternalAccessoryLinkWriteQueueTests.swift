#if os(iOS) || os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8

/// `ExternalAccessoryLinkWriteQueue` の順序保証・分割書込・エラー・タイムアウト・再入ガードを検証します。
@MainActor
final class ExternalAccessoryLinkWriteQueueTests: XCTestCase {
    private let timeout: Duration = .seconds(3)
    private var sleepController: BLEManualSleepController!

    @MainActor
    private final class TimeoutCounter {
        var count = 0
    }

    /// 責務: テストごとに待機手段を初期化します。
    override func setUp() async throws {
        try await super.setUp()
        sleepController = BLEManualSleepController()
    }

    /// 責務: 残った待機を解放します。
    override func tearDown() async throws {
        sleepController?.drain()
        sleepController = nil
        try await super.tearDown()
    }

    /// 未有効化時の `enqueue` は `notReady` で失敗することを検証します。
    ///
    /// 責務: 初期の `isActive == false` と未有効化時エラーを確認します。
    func testEnqueueBeforeActivateFailsWithNotReady() async throws {
        let queue = ExternalAccessoryLinkWriteQueue(completionTimeout: timeout, sleep: sleepController.sleep)
        XCTAssertFalse(queue.isActive)

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1])) }
        try await BLEBoundedWaiter.waitUntil("notReady 失敗") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .failed(.notReady))
        XCTAssertEqual(sleepController.requestCount, 0)
    }

    /// 有効化後の空 `Data` 送信は `session.write` を呼ばず即成功することを検証します。
    ///
    /// 責務: `isActive == true` と空データ境界の無送信成功を確認します。
    func testActivateAndEmptyDataSucceedWithoutWriting() async throws {
        let (queue, session, _) = makeActiveQueue()
        XCTAssertTrue(queue.isActive)

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data()) }
        try await BLEBoundedWaiter.waitUntil("空データ完了") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .succeeded)
        XCTAssertEqual(session.writeCalls, [])
        XCTAssertTrue(sleepController.activeIndices.isEmpty)
    }

    /// 1回で全バイト書込完了すると即成功し、停滞期限を残さないことを検証します。
    ///
    /// 責務: 全バイト一括書込時の正常完了と期限解除を確認します。
    func testSingleShotWriteCompletesImmediatelyWithoutPendingDeadline() async throws {
        let (queue, session, timeouts) = makeActiveQueue()

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1, 2, 3])) }
        try await BLEBoundedWaiter.waitUntil("1回書込完了") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .succeeded)
        XCTAssertEqual(session.writeCalls, [Data([1, 2, 3])])
        XCTAssertTrue(sleepController.activeIndices.isEmpty)
        XCTAssertEqual(timeouts(), 0)
    }

    /// 部分書込とバッファ満杯（`0` 返却）で待機し、`.spaceAvailable` 通知で再開して完了することを検証します。
    ///
    /// 責務: 残りオフセット管理と `handleReadyToSend()` による分割書込再開を確認します。
    func testPartialWriteWaitsForSpaceAvailableAndResumes() async throws {
        let (queue, session, _) = makeActiveQueue()
        var returns = [2, 0, 2]
        session.writeHandler = { _ in returns.removeFirst() }

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data([10, 20, 30, 40])) }
        try await BLEBoundedWaiter.waitUntil("部分書込後に満杯停止") { session.writeCalls.count == 2 }

        XCTAssertEqual(session.writeCalls, [Data([10, 20, 30, 40]), Data([30, 40])])
        XCTAssertFalse(attempt.isFinished)
        XCTAssertEqual(sleepController.activeIndices.count, 1)

        queue.handleReadyToSend()
        try await BLEBoundedWaiter.waitUntil("分割書込完了") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .succeeded)
        XCTAssertEqual(session.writeCalls, [Data([10, 20, 30, 40]), Data([30, 40]), Data([30, 40])])
        XCTAssertTrue(sleepController.activeIndices.isEmpty)
    }

    /// 複数 `enqueue` が呼び出し順にシリアライズされ、先頭ジョブ完了後に次ジョブが送られることを検証します。
    ///
    /// 責務: 待機中の複数ジョブが混ざらず順番通りに書き込まれることを確認します。
    func testMultipleWritesPreserveQueueOrder() async throws {
        let (queue, session, _) = makeActiveQueue()
        var returns = [1, 0, 0]
        session.writeHandler = { data in
            returns.isEmpty ? data.count : returns.removeFirst()
        }

        let first = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1, 2])) }
        try await BLEBoundedWaiter.waitUntil("1件目待機") { session.writeCalls.count == 2 }
        let second = BLEWriteAttemptRecorder { try await queue.enqueue(Data([3, 4])) }
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(session.writeCalls, [Data([1, 2]), Data([2]), Data([2])])

        queue.handleReadyToSend()
        try await BLEBoundedWaiter.waitUntil("全件完了") { first.isFinished && second.isFinished }

        XCTAssertEqual(first.outcome, .succeeded)
        XCTAssertEqual(second.outcome, .succeeded)
        XCTAssertEqual(session.writeCalls, [Data([1, 2]), Data([2]), Data([2]), Data([2]), Data([3, 4])])
    }

    /// `session.write` の負値エラーは現在のジョブだけを `writeFailed` で終え、後続ジョブを進めることを検証します。
    ///
    /// 責務: 書込失敗エラー種別とキュー継続処理を確認します。
    func testNegativeWriteFailsCurrentJobAndAdvancesNext() async throws {
        let (queue, session, _) = makeActiveQueue()
        var firstReturn = -1
        session.writeHandler = { data in
            if firstReturn < 0 {
                let value = firstReturn
                firstReturn = data.count
                return value
            }
            return data.count
        }

        let first = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1])) }
        let second = BLEWriteAttemptRecorder { try await queue.enqueue(Data([2])) }
        try await BLEBoundedWaiter.waitUntil("両件完了") { first.isFinished && second.isFinished }

        XCTAssertEqual(
            first.outcome,
            .failed(.writeFailed(description: "ExternalAccessory output stream write failed."))
        )
        XCTAssertEqual(second.outcome, .succeeded)
        XCTAssertTrue(queue.isActive)
    }

    /// 停滞タイムアウト発火時は待機中の全ジョブを `.timedOut` で終え、`writeDidTimeOut` を通知することを検証します。
    ///
    /// 責務: 進捗なし追加投入で期限が延長されないことと、期限切れ一括失敗・非アクティブ化を確認します。
    func testStallTimeoutFailsAllPendingJobsAndNotifies() async throws {
        let (queue, session, timeouts) = makeActiveQueue()
        session.writeHandler = { _ in 0 }

        let first = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1])) }
        try await BLEBoundedWaiter.waitUntil("初回書込停止") { session.writeCalls.count == 1 }
        let second = BLEWriteAttemptRecorder { try await queue.enqueue(Data([2])) }
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(sleepController.requestCount, 1)
        let deadline = try XCTUnwrap(sleepController.activeIndices.first)

        sleepController.fire(deadline)
        try await BLEBoundedWaiter.waitUntil("タイムアウト決着") { first.isFinished && second.isFinished }

        XCTAssertEqual(first.outcome, .failed(.timedOut))
        XCTAssertEqual(second.outcome, .failed(.timedOut))
        XCTAssertEqual(timeouts(), 1)
        XCTAssertFalse(queue.isActive)
    }

    /// 部分進捗時に期限が張り直され、古い期限の発火ではタイムアウトしないことを検証します。
    ///
    /// 責務: `progressed` に伴う期限更新と世代管理を確認します。
    func testProgressRearmsDeadlineAndIgnoresStaleDeadline() async throws {
        let (queue, session, timeouts) = makeActiveQueue()
        var returns = [1, 0, 1, 0]
        session.writeHandler = { _ in returns.removeFirst() }

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1, 2, 3, 4])) }
        try await BLEBoundedWaiter.waitUntil("初回進捗停止") { sleepController.activeIndices.count == 1 }
        let oldDeadline = try XCTUnwrap(sleepController.activeIndices.first)

        queue.handleReadyToSend()
        try await BLEBoundedWaiter.waitUntil("再進捗による期限張直し") { sleepController.requestCount == 2 }
        sleepController.fire(oldDeadline)
        try await BLEBoundedWaiter.settle()
        XCTAssertFalse(attempt.isFinished)
        XCTAssertEqual(timeouts(), 0)

        let newDeadline = try XCTUnwrap(sleepController.activeIndices.last)
        sleepController.fire(newDeadline)
        try await BLEBoundedWaiter.waitUntil("新期限でタイムアウト") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .failed(.timedOut))
        XCTAssertEqual(timeouts(), 1)
    }

    /// `failAll(with:)` が全待機ジョブを指定エラーで終了し、セッションと期限を解除することを検証します。
    ///
    /// 責務: 強制終了時のエラー伝播・期限キャンセル・以後 `notReady` 化を確認します。
    func testFailAllEndsPendingWritesAndDeactivates() async throws {
        let (queue, session, timeouts) = makeActiveQueue()
        session.writeHandler = { _ in 0 }

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1, 2])) }
        try await BLEBoundedWaiter.waitUntil("書込停止") { sleepController.activeIndices.count == 1 }
        let deadline = try XCTUnwrap(sleepController.activeIndices.first)

        queue.failAll(with: .linkLost)
        try await BLEBoundedWaiter.waitUntil("failAll 完了") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .failed(.linkLost))
        XCTAssertFalse(queue.isActive)
        sleepController.fire(deadline)
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(timeouts(), 0)

        let after = BLEWriteAttemptRecorder { try await queue.enqueue(Data([3])) }
        try await BLEBoundedWaiter.waitUntil("failAll 後の拒否") { after.isFinished }
        XCTAssertEqual(after.outcome, .failed(.notReady))
    }

    /// `session.write` 中に同期的に `failAll` が再入しても継続の二重再開やクラッシュが起きないことを検証します。
    ///
    /// 責務: `pump()` 内の `self.session === session && jobs[0].id == headJobID` 再入ガードを確認します。
    func testSynchronousReentrancyDuringSessionWriteGuardsSafely() async throws {
        let (queue, session, _) = makeActiveQueue()
        session.writeHandler = { _ in
            queue.failAll(with: .stopped)
            return 1
        }

        let attempt = BLEWriteAttemptRecorder { try await queue.enqueue(Data([1, 2])) }
        try await BLEBoundedWaiter.waitUntil("同期再入完了") { attempt.isFinished }

        XCTAssertEqual(attempt.outcome, .failed(.stopped))
        XCTAssertFalse(queue.isActive)
    }

    private func makeActiveQueue() -> (ExternalAccessoryLinkWriteQueue, ExternalAccessorySessionPortFake, @MainActor () -> Int) {
        let session = ExternalAccessorySessionPortFake()
        let queue = ExternalAccessoryLinkWriteQueue(completionTimeout: timeout, sleep: sleepController.sleep)
        let counter = TimeoutCounter()
        queue.writeDidTimeOut = { counter.count += 1 }
        queue.activate(session)
        addTeardownBlock { @MainActor in queue.failAll(with: .stopped) }
        return (queue, session, { counter.count })
    }
}
#endif
