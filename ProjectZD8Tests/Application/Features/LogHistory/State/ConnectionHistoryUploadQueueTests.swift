import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryUploadQueue` の FIFO 順序、重複排除、現在実行中・削除対象の除外、全消去を検証します。
final class ConnectionHistoryUploadQueueTests: XCTestCase {
    /// 空キューの初期状態と境界操作が安全であることを検証します。
    ///
    /// 責務: 初期状態が空であり、空状態での取り出し・削除・全消去が副作用や異常を起こさないことを確認します。
    func testInitialAndEmptyQueueBehavior() {
        var queue = ConnectionHistoryUploadQueue()

        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
        XCTAssertNil(queue.dequeueNext())

        queue.remove(ConnectionSessionID())
        queue.removeAll()
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
    }

    /// 登録した順にセッション識別子を取り出せることを検証します。
    ///
    /// 責務: FIFO 順序の保持と取り出しごとの件数変化を確認します。
    func testEnqueueDequeuePreservesFIFOOrder() {
        var queue = ConnectionHistoryUploadQueue()
        let first = ConnectionSessionID()
        let second = ConnectionSessionID()
        let third = ConnectionSessionID()

        XCTAssertTrue(queue.enqueue(first, currentlyUploadingID: nil))
        XCTAssertTrue(queue.enqueue(second, currentlyUploadingID: nil))
        XCTAssertTrue(queue.enqueue(third, currentlyUploadingID: nil))
        XCTAssertFalse(queue.isEmpty)
        XCTAssertEqual(queue.count, 3)

        XCTAssertEqual(queue.dequeueNext(), first)
        XCTAssertEqual(queue.dequeueNext(), second)
        XCTAssertEqual(queue.dequeueNext(), third)
        XCTAssertNil(queue.dequeueNext())
        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
    }

    /// 実行中と一致する識別子および既に待機中の識別子を重複登録しないことを検証します。
    ///
    /// 責務: 実行中一致のスキップ、待機中重複のスキップ、取り出し後の再登録許可を確認します。
    func testEnqueueDeduplicatesQueuedAndCurrentlyUploadingIDs() {
        var queue = ConnectionHistoryUploadQueue()
        let uploading = ConnectionSessionID()
        let queued = ConnectionSessionID()

        XCTAssertFalse(queue.enqueue(uploading, currentlyUploadingID: uploading))
        XCTAssertTrue(queue.isEmpty)

        XCTAssertTrue(queue.enqueue(queued, currentlyUploadingID: uploading))
        XCTAssertFalse(queue.enqueue(queued, currentlyUploadingID: uploading))
        XCTAssertEqual(queue.count, 1)

        XCTAssertEqual(queue.dequeueNext(), queued)
        XCTAssertTrue(queue.enqueue(queued, currentlyUploadingID: uploading))
        XCTAssertEqual(queue.count, 1)
    }

    /// 指定したセッションだけを待機列から除外し、残りの順序を保つことを検証します。
    ///
    /// 責務: 削除対象セッションの除外と未登録 ID 削除時の無影響を確認します。
    func testRemoveDeletesOnlyTargetSession() {
        var queue = ConnectionHistoryUploadQueue()
        let first = ConnectionSessionID()
        let target = ConnectionSessionID()
        let last = ConnectionSessionID()
        let unknown = ConnectionSessionID()

        queue.enqueue(first, currentlyUploadingID: nil)
        queue.enqueue(target, currentlyUploadingID: nil)
        queue.enqueue(last, currentlyUploadingID: nil)

        queue.remove(unknown)
        XCTAssertEqual(queue.count, 3)

        queue.remove(target)
        XCTAssertEqual(queue.count, 2)
        XCTAssertEqual(queue.dequeueNext(), first)
        XCTAssertEqual(queue.dequeueNext(), last)
        XCTAssertNil(queue.dequeueNext())
    }

    /// `removeAll` で全待機セッションを破棄できることを検証します。
    ///
    /// 責務: アカウント切替や自動アップロード無効化時の全消去を確認します。
    func testRemoveAllClearsAllQueuedSessions() {
        var queue = ConnectionHistoryUploadQueue()
        queue.enqueue(ConnectionSessionID(), currentlyUploadingID: nil)
        queue.enqueue(ConnectionSessionID(), currentlyUploadingID: nil)

        queue.removeAll()

        XCTAssertTrue(queue.isEmpty)
        XCTAssertEqual(queue.count, 0)
        XCTAssertNil(queue.dequeueNext())
    }
}
