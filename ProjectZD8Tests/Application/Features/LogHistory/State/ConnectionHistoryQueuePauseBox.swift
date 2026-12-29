import Foundation
@testable import ProjectZD8

/// キャンセル可能な一時停止ゲートを汎用管理するテスト用ヘルパーです。
@MainActor
final class ConnectionHistoryQueuePauseBox<Key: Hashable & Sendable, Value: Sendable> {
    /// 待機中の継続マップです。
    private var continuations: [Key: CheckedContinuation<Value, any Error>] = [:]

    /// 指定キーが停止待機中かどうかを返します。
    ///
    /// 責務: テスト側からの待機到達判定を提供します。
    func isWaiting(for key: Key) -> Bool {
        continuations[key] != nil
    }

    /// 指定キーで再開またはキャンセルされるまで待機します。
    ///
    /// 責務: 非同期処理を任意の境界で一時停止させ、タスクキャンセル時には即時離脱します。
    func pause(for key: Key) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, any Error>) in
                enqueue(continuation, for: key)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancel(for: key)
            }
        }
    }

    /// 待機継続を登録します。既にキャンセル済みなら即時終了します。
    ///
    /// 責務: 登録とキャンセル検査を同期的に実行します。
    private func enqueue(_ continuation: CheckedContinuation<Value, any Error>, for key: Key) {
        if Task.isCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        continuations[key] = continuation
    }

    /// 指定キーの待機継続をキャンセルで再開します。
    ///
    /// 責務: `@MainActor` 上で安全に 1 回だけ継続を再開します。
    private func cancel(for key: Key) {
        continuations.removeValue(forKey: key)?.resume(throwing: CancellationError())
    }

    /// 指定キーの待機を成功値で再開します。
    ///
    /// 責務: 一時停止中の処理を正常完了へ進めます。
    func resume(for key: Key, returning value: Value) {
        continuations.removeValue(forKey: key)?.resume(returning: value)
    }

    /// 指定キーの待機をエラーで再開します。
    ///
    /// 責務: 一時停止中の処理へ任意の失敗を注入します。
    func fail(for key: Key, error: any Error) {
        continuations.removeValue(forKey: key)?.resume(throwing: error)
    }
}
