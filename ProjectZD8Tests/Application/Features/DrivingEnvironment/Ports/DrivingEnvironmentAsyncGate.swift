import Foundation

/// 非同期のポート処理を任意の地点で一時停止・再開・キャンセルドレイン検証させるテスト用ゲートです。
nonisolated final class DrivingEnvironmentAsyncGate: @unchecked Sendable {
    /// 1 件の待機スロットを 1 回だけ解決するロック付きラッパーです。
    private final class ContinuationSlot: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Void, any Error>?
        private var result: Result<Void, any Error>?

        /// 継続を登録し、既に結果が決まっていれば即座に再開します。
        ///
        /// 責務: キャンセルとの競合時でも二重 `resume` を防ぎつつ 1 回だけ待機を解決します。
        func attach(_ continuation: CheckedContinuation<Void, any Error>) {
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(with: result)
                return
            }
            self.continuation = continuation
            lock.unlock()
        }

        /// スロットを結果で確定し、待機中の継続があれば 1 回だけ再開します。
        ///
        /// 責務: 先着した通常解放またはキャンセルの結果で継続を確定します。
        func resolve(_ result: Result<Void, any Error>) {
            lock.lock()
            guard self.result == nil else {
                lock.unlock()
                return
            }
            self.result = result
            let target = continuation
            continuation = nil
            lock.unlock()
            target?.resume(with: result)
        }
    }

    private let lock = NSLock()
    private var isHeld = false
    private var shouldHoldDrainOnCancel = false
    private var slots: [ContinuationSlot] = []
    private var drainContinuations: [CheckedContinuation<Void, Never>] = []
    private var _waitingCount = 0
    private var _cancelledCount = 0

    /// ゲートを閉じて待機中の呼び出し数です。
    var waitingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _waitingCount
    }

    /// ゲート待機中にキャンセルを観測した回数です。
    var cancelledCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _cancelledCount
    }

    /// ドレイン待ちに入っているタスク数です。
    var drainWaitingCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return drainContinuations.count
    }

    /// 空のゲートを生成します。
    ///
    /// 責務: 初期状態（開放状態）のゲートを初期化します。
    init() {}

    /// ゲートを閉じ、以後の呼び出しを一時停止させます。
    ///
    /// 責務: `releaseAll()` が呼ばれるまで後続の待機要求を停止状態にします。
    func hold(holdDrainOnCancel: Bool = false) {
        lock.lock()
        isHeld = true
        shouldHoldDrainOnCancel = holdDrainOnCancel
        lock.unlock()
    }

    /// ゲートが閉じていれば解放またはキャンセルまで待機します。
    ///
    /// 責務: テスト側が設定した地点で処理を一時停止し、キャンセル時のドレイン待機も制御します。
    /// - Throws: キャンセルされた場合は `CancellationError`。
    func waitIfHeld() async throws {
        let shouldWait: Bool = lock.withLock { isHeld }
        guard shouldWait else {
            try Task.checkCancellation()
            return
        }
        let slot = ContinuationSlot()
        let holdDrain = lock.withLock { () -> Bool in
            slots.append(slot)
            _waitingCount += 1
            return shouldHoldDrainOnCancel
        }
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    slot.attach(continuation)
                }
            } onCancel: {
                slot.resolve(.failure(CancellationError()))
            }
        } catch is CancellationError {
            lock.withLock { _cancelledCount += 1 }
            if holdDrain {
                await withCheckedContinuation { continuation in
                    lock.withLock { drainContinuations.append(continuation) }
                }
            }
            throw CancellationError()
        }
    }

    /// キャンセル後のドレイン待機だけを解放します。
    ///
    /// 責務: キャンセルを観測した後処理の完了タイミングをテスト側から決定的に進めます。
    func releaseDrain() {
        let targets: [CheckedContinuation<Void, Never>] = lock.withLock {
            let current = drainContinuations
            drainContinuations.removeAll()
            return current
        }
        targets.forEach { $0.resume() }
    }

    /// 保持状態とすべての待機・ドレイン継続を解放します。
    ///
    /// 責務: テスト完了や `tearDown` 時に宙吊りの待機タスクをすべて再開させます。
    func releaseAll() {
        let (pendingSlots, pendingDrains) = lock.withLock { () -> ([ContinuationSlot], [CheckedContinuation<Void, Never>]) in
            isHeld = false
            shouldHoldDrainOnCancel = false
            let currentSlots = slots
            let currentDrains = drainContinuations
            slots.removeAll()
            drainContinuations.removeAll()
            return (currentSlots, currentDrains)
        }
        pendingSlots.forEach { $0.resolve(.success(())) }
        pendingDrains.forEach { $0.resume() }
    }
}
