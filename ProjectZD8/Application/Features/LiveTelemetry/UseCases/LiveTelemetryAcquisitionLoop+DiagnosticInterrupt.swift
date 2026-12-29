import Foundation
import Synchronization

/// 呼び出し側の単発診断要求と実行タスクの進行状態を原子的に調停するロック付きスロットです。
nonisolated private final class DiagnosticInterruptSlot<Value: Sendable>: Sendable {
    /// スロット内部の排他状態です。
    private enum Phase {
        case waiting(CheckedContinuation<Value, any Error>?)
        case starting(CheckedContinuation<Value, any Error>?, cancelled: Bool)
        case running(CheckedContinuation<Value, any Error>?, task: Task<Void, Never>)
        case resolved(Result<Value, any Error>)
    }

    /// 呼び出し元キャンセル時のロック外アクションです。
    private enum CancelAction {
        case none
        case resumeFailure(CheckedContinuation<Value, any Error>?)
        case cancelTask(Task<Void, Never>)
    }

    /// 状態保護ミューテックスです。
    private let phase = Mutex<Phase>(.waiting(nil))

    /// 待機継続を接続します。既に確定済みの場合はロック外で即座に再開します。
    ///
    /// 責務: キュー登録とキャンセル通知の前後関係にかかわらず継続を1回だけ解決します。
    /// - Parameter continuation: 呼び出し側が待機している投げ出し継続。
    func attach(_ continuation: CheckedContinuation<Value, any Error>) {
        let immediate: Result<Value, any Error>? = phase.withLock { current in
            switch current {
            case .waiting:
                current = .waiting(continuation)
                return nil
            case let .starting(_, cancelled):
                current = .starting(continuation, cancelled: cancelled)
                return nil
            case let .running(_, task):
                current = .running(continuation, task: task)
                return nil
            case let .resolved(result):
                return result
            }
        }
        if let immediate {
            continuation.resume(with: immediate)
        }
    }

    /// 待機中から開始準備中へ遷移させます。既にキャンセル等で確定済みの場合は `false` を返します。
    ///
    /// 責務: キャンセル済みエントリに対する不要な実行タスク生成を防ぎます。
    /// - Returns: 実行を開始してよい場合は `true`。
    func beginStarting() -> Bool {
        phase.withLock { current in
            guard case let .waiting(continuation) = current else { return false }
            current = .starting(continuation, cancelled: false)
            return true
        }
    }

    /// 開始済みタスクを結び付け、準備中に届いたキャンセル要求があれば即座に伝播します。
    ///
    /// 責務: タスク生成直前の極小ウィンドウに届いたキャンセルを取りこぼさず伝播します。
    /// - Parameter task: 単発診断処理を実行するタスク。
    func attachTask(_ task: Task<Void, Never>) {
        let shouldCancel = phase.withLock { current -> Bool in
            guard case let .starting(continuation, cancelled) = current else { return false }
            current = .running(continuation, task: task)
            return cancelled
        }
        if shouldCancel {
            task.cancel()
        }
    }

    /// 実行結果またはエラーでスロットを確定し、待機中の継続があれば1回だけ再開します。
    ///
    /// 責務: 正常完了・エラー・強制ドレインのいずれが先着しても二重 `resume` を防止します。
    /// - Parameter result: 確定させる結果。
    func finish(with result: Result<Value, any Error>) {
        let continuation = phase.withLock { current -> CheckedContinuation<Value, any Error>? in
            let pending = Self.pendingContinuation(in: current)
            guard !Self.isResolved(current) else { return nil }
            current = .resolved(result)
            return pending
        }
        continuation?.resume(with: result)
    }

    /// 呼び出し側のタスクキャンセルを適用します。
    ///
    /// 責務: 未開始であれば即座に `CancellationError` で失敗確定し、実行中であればタスクへキャンセルを伝播します。
    func cancelFromCaller() {
        let action = phase.withLock { current -> CancelAction in
            switch current {
            case let .waiting(continuation):
                current = .resolved(.failure(CancellationError()))
                return .resumeFailure(continuation)
            case let .starting(continuation, _):
                current = .starting(continuation, cancelled: true)
                return .none
            case let .running(_, task):
                return .cancelTask(task)
            case .resolved:
                return .none
            }
        }
        switch action {
        case .none:
            break
        case let .resumeFailure(continuation):
            continuation?.resume(throwing: CancellationError())
        case let .cancelTask(task):
            task.cancel()
        }
    }

    /// 未解決状態に結び付いている待機継続を取り出します。
    ///
    /// 責務: 各フェーズから待機継続を安全に参照します。
    private static func pendingContinuation(in phase: Phase) -> CheckedContinuation<Value, any Error>? {
        switch phase {
        case let .waiting(continuation): continuation
        case let .starting(continuation, _): continuation
        case let .running(continuation, _): continuation
        case .resolved: nil
        }
    }

    /// スロットが既に解決済みかどうかを返します。
    ///
    /// 責務: 二重確定を防ぐ判定を簡潔にします。
    private static func isResolved(_ phase: Phase) -> Bool {
        if case .resolved = phase { return true }
        return false
    }
}

extension LiveTelemetryAcquisitionLoop {
    /// ラウンド境界で順番待ちする単発診断要求のエントリです。
    struct PendingDiagnosticInterruptRequest: Sendable {
        /// キャンセル除去用の一意識別子です。
        let id: UUID
        /// 待機中に中断または停止されたときに失敗を通知する処理です。
        let cancel: @Sendable (any Error) -> Void
        /// 実行順到達時に単発診断タスクを生成して返す処理です。既にキャンセル済みなら `nil` を返します。
        let startTaskIfPending: @Sendable () -> Task<Void, Never>?
    }

    /// ライブ取得ループと物理チャネルを調停しながら単発診断処理を実行します。
    ///
    /// 責務: ライブ稼働中はラウンド境界の単発割り込み（途切れ回復中・一時停止中は即座に `.acquisitionPaused` 拒否）、
    /// 非稼働中は直列排他で診断処理を実行し、チャネル競合や継続リークを防ぎます。
    /// - Parameter operation: 共有 OBD チャネル上で実行する診断処理。
    /// - Returns: 診断処理の戻り値。
    /// - Throws: `DiagnosticTroubleCodeReadError.acquisitionPaused`、`CancellationError`、または診断処理のエラー。
    func executeDiagnosticInterrupt<Output: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        while true {
            try Task.checkCancellation()
            if runningTask != nil {
                return try await enqueueOrRejectDuringAcquisition(operation)
            }
            if let active = activeDiagnosticTask {
                try await waitForOutsideDiagnosticCompletion(active)
                continue
            }
            return try await runOutsidePolling(operation)
        }
    }

    /// ライブ稼働中の診断要求を状態に応じて即座に拒否またはラウンド境界待機キューへ積みます。
    ///
    /// 責務: 回復中・一時停止中の要求を `.acquisitionPaused` で拒否し、通常取得中のみキャンセル安全に待機させます。
    /// - Parameter operation: 割り込み実行する診断処理。
    /// - Returns: 診断処理の戻り値。
    private func enqueueOrRejectDuringAcquisition<Output: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        guard !isDiagnosticBlockedByInterruption else {
            throw DiagnosticTroubleCodeReadError.acquisitionPaused
        }
        let requestID = UUID()
        let slot = DiagnosticInterruptSlot<Output>()
        let entry = makePendingEntry(id: requestID, slot: slot, operation: operation)
        pendingDiagnosticRequests.append(entry)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                slot.attach(continuation)
            }
        } onCancel: {
            slot.cancelFromCaller()
            Task { await self.removePendingDiagnosticRequest(id: requestID) }
        }
    }

    /// ライブ非稼働中に進行中の先行診断タスク完了をキャンセル可能に待機します。
    ///
    /// 責務: 呼び出し元が待機中にキャンセルされても、先行診断タスクには影響を与えず待機側のみ即座に解除します。
    /// - Parameter task: 完了を待つ先行診断タスク。
    private func waitForOutsideDiagnosticCompletion(_ task: Task<Void, Never>) async throws {
        try Task.checkCancellation()
        let waiterSlot = DiagnosticInterruptSlot<Void>()
        let waitTask = Task {
            await task.value
            waiterSlot.finish(with: .success(()))
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiterSlot.attach(continuation)
            }
        } onCancel: {
            waiterSlot.cancelFromCaller()
            waitTask.cancel()
        }
    }

    /// ライブ非稼働中の単発診断処理を `activeDiagnosticTask` として排他実行します。
    ///
    /// 責務: 実行タスクの完了まで `activeDiagnosticTask` を保持し、`start(_:)` や後続要求との物理チャネル競合を防ぎます。
    /// - Parameter operation: 実行する診断処理。
    /// - Returns: 診断処理の戻り値。
    private func runOutsidePolling<Output: Sendable>(
        _ operation: @escaping @Sendable () async throws -> Output
    ) async throws -> Output {
        let slot = DiagnosticInterruptSlot<Output>()
        _ = slot.beginStarting()
        let task = Self.makeDiagnosticTask(slot: slot, operation: operation)
        activeDiagnosticTask = task
        slot.attachTask(task)
        do {
            let value = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    slot.attach(continuation)
                }
            } onCancel: {
                slot.cancelFromCaller()
            }
            await clearActiveDiagnosticTask(task)
            return value
        } catch {
            await clearActiveDiagnosticTask(task)
            throw error
        }
    }

    /// 待機キューエントリを生成します。
    ///
    /// 責務: `DiagnosticInterruptSlot` と実行処理を待機エントリへ束ねます。
    private func makePendingEntry<Output: Sendable>(
        id: UUID,
        slot: DiagnosticInterruptSlot<Output>,
        operation: @escaping @Sendable () async throws -> Output
    ) -> PendingDiagnosticInterruptRequest {
        PendingDiagnosticInterruptRequest(
            id: id,
            cancel: { error in slot.finish(with: .failure(error)) },
            startTaskIfPending: {
                guard slot.beginStarting() else { return nil }
                let task = Self.makeDiagnosticTask(slot: slot, operation: operation)
                slot.attachTask(task)
                return task
            }
        )
    }

    /// スロットを完了させる非構造化診断タスクを生成します。
    ///
    /// 責務: 診断処理を実行し、戻り値または送出エラーを1回限りスロットへ反映します。
    nonisolated private static func makeDiagnosticTask<Output: Sendable>(
        slot: DiagnosticInterruptSlot<Output>,
        operation: @escaping @Sendable () async throws -> Output
    ) -> Task<Void, Never> {
        Task {
            do {
                let value = try await operation()
                slot.finish(with: .success(value))
            } catch {
                slot.finish(with: .failure(error))
            }
        }
    }

    /// ラウンド境界で先頭の待機中診断要求を1件だけ実行し、その所要単調時間（ナノ秒）を返します。
    ///
    /// 責務: 途切れ状態に入っていなければ先頭の有効な要求を完了まで実行し、通常ポーリングへの影響を最小化します。
    /// - Returns: 割り込みを実行した場合の所要ナノ秒数。要求がなければ `nil`。
    func drainNextDiagnosticInterruptIfPresent() async throws -> UInt64? {
        guard !pendingDiagnosticRequests.isEmpty, !isDiagnosticBlockedByInterruption else {
            return nil
        }
        while !pendingDiagnosticRequests.isEmpty {
            let entry = pendingDiagnosticRequests.removeFirst()
            guard let task = entry.startTaskIfPending() else { continue }
            let started = clock.nowNanoseconds()
            activeDiagnosticTask = task
            await clearActiveDiagnosticTask(task)
            let ended = clock.nowNanoseconds()
            try Task.checkCancellation()
            return ended >= started ? ended - started : 0
        }
        return nil
    }

    /// 指定した実行中診断タスクの終了を待ち、参照を解放します。
    ///
    /// 責務: `task.value` 完了後にのみ `activeDiagnosticTask` を解放し、後続のチャネル利用との競合を防ぎます。
    private func clearActiveDiagnosticTask(_ task: Task<Void, Never>) async {
        await task.value
        if activeDiagnosticTask == task {
            activeDiagnosticTask = nil
        }
    }

    /// キャンセルされた待機エントリをキューから除去します。
    ///
    /// 責務: キャンセル済み待機要求がキューに滞留することを防ぎます。
    private func removePendingDiagnosticRequest(id: UUID) {
        pendingDiagnosticRequests.removeAll { $0.id == id }
    }

    /// 待機中の診断要求をすべて指定エラーで即座に解放します。
    ///
    /// 責務: 取得停止・世代交代・途切れ検知時に未実行の待機継続をリークなく即時終了させます。
    /// - Parameter error: 各待機要求へ返却するエラー。
    func drainPendingDiagnostics(throwing error: any Error) {
        let entries = pendingDiagnosticRequests
        pendingDiagnosticRequests.removeAll()
        for entry in entries {
            entry.cancel(error)
        }
    }

    /// 回復中・一時停止中への移行を記録し、待機中の診断要求を `.acquisitionPaused` で即座に拒否します。
    ///
    /// 責務: `LiveTelemetryAcquisitionRecovery` と物理チャネルが競合する区間への割り込み進入を遮断します。
    func enterDiagnosticBlockedState() {
        isDiagnosticBlockedByInterruption = true
        drainPendingDiagnostics(throwing: DiagnosticTroubleCodeReadError.acquisitionPaused)
    }

    /// 回復完了に伴い診断割り込みの受付を再開します。
    ///
    /// 責務: 新しい取得区間へ戻った後に単発診断要求を再び受け付けられるようにします。
    func exitDiagnosticBlockedState() {
        isDiagnosticBlockedByInterruption = false
    }

    /// 現在実行中の診断割り込みタスクがあれば完了まで待機します。
    ///
    /// 責務: 取得ループ終了時の `telemetry.endSession()` より前に進行中の診断後始末を確実に終わらせます。
    func waitForActiveDiagnosticTaskIfNeeded() async {
        guard let task = activeDiagnosticTask else { return }
        await clearActiveDiagnosticTask(task)
    }
}
