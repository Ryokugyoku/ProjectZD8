import Foundation
import XCTest
@testable import ProjectZD8

/// `BLEAdapterLinkMonotonicSleeper` のサスペンド耐性待機と絶対期限判定を検証します。
@MainActor
final class BLEAdapterLinkMonotonicSleeperTests: XCTestCase {
    /// 待機中に時計が期限を超えて進んだ場合は再待機せず即座に完了することを検証します。
    ///
    /// 責務: バックグラウンドサスペンド復帰時に絶対期限超過を検知して1回の待機で抜けることを確認します。
    func testReturnsAfterSingleWaitWhenClockJumpsPastDeadline() async throws {
        let clock = ManualMonotonicClock(initialNanoseconds: 1_000_000_000)
        var requested: [Duration] = []
        let sleeper = BLEAdapterLinkMonotonicSleeper(clock: clock) { duration in
            requested.append(duration)
            clock.advance(byNanoseconds: 12_000_000_000)
        }

        try await sleeper.sleep(for: .seconds(5))

        XCTAssertEqual(requested, [.seconds(5)])
    }

    /// 早期復帰した場合は残り時間だけ再度待機し、絶対期限到達後に完了することを検証します。
    ///
    /// 責務: OS待機が途中で返っても残り時間で再待機し、期限まで待ち切ることを確認します。
    func testWaitsRemainingDurationWhenWaitReturnsEarly() async throws {
        let clock = ManualMonotonicClock(initialNanoseconds: 0)
        var requested: [Duration] = []
        let sleeper = BLEAdapterLinkMonotonicSleeper(clock: clock) { duration in
            requested.append(duration)
            if requested.count == 1 {
                clock.advance(byNanoseconds: 2_000_000_000)
            } else {
                clock.advance(byNanoseconds: 3_000_000_000)
            }
        }

        try await sleeper.sleep(for: .seconds(5))

        XCTAssertEqual(requested, [.seconds(5), .seconds(3)])
    }

    /// 0以下の時間では待機処理を呼び出さず即座に戻ることを検証します。
    ///
    /// 責務: 非正時間の指定が無駄な待機を発生させないことを確認します。
    func testNonPositiveDurationDoesNotWait() async throws {
        let clock = ManualMonotonicClock()
        var waitCount = 0
        let sleeper = BLEAdapterLinkMonotonicSleeper(clock: clock) { _ in
            waitCount += 1
        }

        try await sleeper.sleep(for: .zero)
        try await sleeper.sleep(for: .milliseconds(-10))

        XCTAssertEqual(waitCount, 0)
    }

    /// `timeoutTask` が期限到達で1回発火し、キャンセル時は発火しないことを検証します。
    ///
    /// 責務: 期限監視タスクの発火とキャンセル抑制を確認します。
    func testTimeoutTaskFiresOnExpireAndSkipsWhenCancelled() async throws {
        let clock = ManualMonotonicClock()
        let sleeper = BLEAdapterLinkMonotonicSleeper(clock: clock) { _ in
            clock.advance(byNanoseconds: 1_000_000_000)
        }
        var firedCount = 0
        let task = sleeper.timeoutTask(after: .seconds(1)) {
            firedCount += 1
        }
        await task.value
        XCTAssertEqual(firedCount, 1)

        let controller = BLEManualSleepController()
        defer { controller.drain() }
        let manualSleeper = BLEAdapterLinkMonotonicSleeper(clock: clock, wait: controller.sleep)
        var cancelledFired = 0
        let cancellable = manualSleeper.timeoutTask(after: .seconds(1)) {
            cancelledFired += 1
        }
        try await BLEBoundedWaiter.waitUntil("sleep armed") { controller.requestCount == 1 }
        cancellable.cancel()
        controller.fire(0)
        await cancellable.value
        XCTAssertEqual(cancelledFired, 0)
    }
}
