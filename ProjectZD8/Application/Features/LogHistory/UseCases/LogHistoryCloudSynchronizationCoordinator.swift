import Foundation

/// 接続履歴と後処理における CloudKit 同期・アップロード・削除処理を単一の FIFO 直列キューで排他制御します。
///
/// 複数の起点(`ConnectionHistoryModel` の同期・個別アップロード・全端末削除、`DeleteVehicleWithSessionsUseCase`、
/// `IOSPostSessionProcessingComposition` の `BGProcessingTask` および即時軌跡アップロード)が同一アカウント上で
/// 並走し、削除済みデータの復活や `.integrityConflict` を起こすのを防ぎます。
/// アカウント削除や遠隔失効時は停止ゲートを閉じて実行中処理をキャンセルし、アイドル状態まで待機できます。
@MainActor
final class LogHistoryCloudSynchronizationCoordinator {
    /// 実行順番待ちの1件を表す待機エントリです。
    private struct Waiter {
        /// 待機キャンセル時に該当エントリを一意に特定する識別子です。
        let id: UUID
        /// 順番到達またはキャンセルで1回だけ再開する継続です。
        let continuation: CheckedContinuation<Void, any Error>
    }

    /// 現在いずれかの処理が排他所有権を保持しているかどうかです。
    private var isExecuting = false
    /// アカウント削除ドレイン等により新規・待機中の処理を受け付けない停止状態かどうかです。
    private(set) var isSuspended = false
    /// 現在実行中の内側タスクをキャンセルするためのクロージャです。
    private var activeCancellation: (() -> Void)?
    /// 実行順番を待っている待機列です(FIFO)。
    private var waiters: [Waiter] = []
    /// 実行完了によるアイドル到達を待っているドレイン待機者の継続一覧です。
    private var idleContinuations: [CheckedContinuation<Void, Never>] = []

    /// 現在排他処理を実行中かどうかを返します。
    var isActive: Bool { isExecuting }

    /// 順番待ちキューに積まれている待機者数を返します。
    var pendingWaiterCount: Int { waiters.count }

    /// 空の待機状態でコーディネータを生成します。
    ///
    /// 責務: 非同期排他キューを初期状態で構成します。
    nonisolated init() {}

    /// 破棄時に残存する継続と実行中処理を確実に解放し、継続リークを防ぎます。
    isolated deinit {
        activeCancellation?()
        activeCancellation = nil
        let remainingWaiters = waiters
        waiters.removeAll()
        for waiter in remainingWaiters {
            waiter.continuation.resume(throwing: CancellationError())
        }
        let remainingIdle = idleContinuations
        idleContinuations.removeAll()
        for continuation in remainingIdle {
            continuation.resume()
        }
    }

    /// 排他所有権を取得し、他処理と直列化して非同期処理を実行します。
    ///
    /// 責務: 停止中または待機中・実行中のキャンセルを即時伝播しつつ、FIFO 順で1件ずつ処理を実行して結果を返します。
    /// 再入(この処理の内部から再び `perform` を呼ぶこと)はデッドロックするため禁止です。
    /// - Parameter operation: 排他区間で実行する非同期処理。
    /// - Returns: `operation` の戻り値。
    /// - Throws: 停止中・キャンセル時は `CancellationError`、それ以外は `operation` が投げたエラー。
    func perform<T: Sendable>(
        _ operation: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        guard !isSuspended else { throw CancellationError() }
        try Task.checkCancellation()
        if isExecuting {
            try await waitForTurn()
        } else {
            isExecuting = true
        }
        defer { releaseExecution() }
        guard !isSuspended else { throw CancellationError() }
        try Task.checkCancellation()
        return try await executeOperation(operation)
    }

    /// 同期的に停止ゲートを閉じ、実行中の処理と待機中の要求をすべてキャンセルします。
    ///
    /// 責務: 呼び出し直後から新規 `perform` を拒否し、現在実行中・待機中の処理へキャンセルを即時発行します。
    func beginSuspension() {
        isSuspended = true
        activeCancellation?()
        let pendingWaiters = waiters
        waiters.removeAll()
        for waiter in pendingWaiters {
            waiter.continuation.resume(throwing: CancellationError())
        }
    }

    /// 停止ゲートを閉じて進行中処理をキャンセルし、完全にアイドル状態になるまで待ちます。
    ///
    /// 責務: すべてのクラウド同期・アップロード・削除処理が停止し実行中が 0 件になるまで待機します。
    func suspendAndDrain() async {
        beginSuspension()
        guard isExecuting else { return }
        await withCheckedContinuation { continuation in
            idleContinuations.append(continuation)
        }
    }

    /// 停止ゲートを解除し、再び `perform` を受け付けられる状態へ戻します。
    ///
    /// 責務: 削除失敗復帰や再サインイン時に排他直列化を再開します。
    func resume() {
        isSuspended = false
    }

    /// 先行処理が終わるまで待機列の末尾で順番を待ちます。
    ///
    /// 責務: FIFO で待機し、呼び出し元タスクのキャンセル時は `@MainActor` 上で安全に列から離脱します。
    private func waitForTurn() async throws {
        let waiterID = UUID()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                enqueueWaiter(id: waiterID, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(id: waiterID)
            }
        }
    }

    /// 待機エントリを待機列へ登録します。開始時点で停止中またはキャンセル済みなら即座にエラーで再開します。
    ///
    /// 責務: 待機登録直前のキャンセル・停止状態を検査し、問題なければ FIFO 待機列の末尾へ追加します。
    /// - Parameters:
    ///   - id: 待機エントリの識別子。
    ///   - continuation: 順番到達またはキャンセル時に再開する継続。
    private func enqueueWaiter(id: UUID, continuation: CheckedContinuation<Void, any Error>) {
        if Task.isCancelled || isSuspended {
            continuation.resume(throwing: CancellationError())
            return
        }
        waiters.append(Waiter(id: id, continuation: continuation))
    }

    /// 指定識別子の待機エントリがまだ待機列にあれば取り除き、キャンセルで再開します。
    ///
    /// 責務: 待機中キャンセルと通常起床・停止の競合による二重 `resume` を防ぎます。
    /// - Parameter id: キャンセル対象の待機エントリ識別子。
    private func cancelWaiter(id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        let waiter = waiters.remove(at: index)
        waiter.continuation.resume(throwing: CancellationError())
    }

    /// 排他所有権保持中に内側タスクとして処理を実行し、親タスクのキャンセルを伝播します。
    ///
    /// 責務: 実行中のキャンセル手段を `activeCancellation` に登録し、完了またはキャンセル時に必ず解放します。
    /// - Parameter operation: 実行する非同期処理。
    /// - Returns: `operation` の戻り値。
    private func executeOperation<T: Sendable>(
        _ operation: @escaping @MainActor () async throws -> T
    ) async throws -> T {
        let innerTask = Task { @MainActor in
            try await operation()
        }
        activeCancellation = { innerTask.cancel() }
        defer { activeCancellation = nil }
        return try await withTaskCancellationHandler {
            try await innerTask.value
        } onCancel: {
            innerTask.cancel()
        }
    }

    /// 実行所有権を解放し、待機者がいれば所有権を落とさず次へ引き継ぎます。
    ///
    /// 責務: `isExecuting` を `false` へ落とさずに次待機者を起こすことで起床前の割り込みや早期アイドル誤認を防ぎ、
    /// 待機者がいなければアイドル待機中の継続をすべて再開します。
    private func releaseExecution() {
        activeCancellation = nil
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.continuation.resume(returning: ())
            return
        }
        isExecuting = false
        let pendingIdle = idleContinuations
        idleContinuations.removeAll()
        for continuation in pendingIdle {
            continuation.resume()
        }
    }
}
