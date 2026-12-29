import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 解析画面の一括取得ポート(`SessionRoadRegulationBatchImportPort`)の Fake です。
///
/// 呼び出し履歴の記録と、状態スナップショットストリームの任意送出・購読終了検知を提供します。
@MainActor
final class SessionRoadRegulationBatchImportPortFake: SessionRoadRegulationBatchImportPort {
    /// 現在のスナップショットです。
    var currentSnapshot: SessionRoadRegulationBatchImportSnapshot
    /// 購読開始時に `currentSnapshot` をストリーム先頭で送出するかどうかです。
    var yieldsCurrentSnapshotOnObserve = true
    /// `observeSnapshots()` が呼ばれた回数です。
    private(set) var observeCallCount = 0
    /// 購読が終了（キャンセル等）した回数です。
    private(set) var terminatedStreamCount = 0
    /// `startBatchImport(prefectures:)` で渡された県一覧の履歴です。
    private(set) var startedPrefecturesHistory: [[JapanesePrefectureCode]] = []
    /// `retryRemainingBatchImport()` が呼ばれた回数です。
    private(set) var retryCallCount = 0
    /// `cancelBatchImport()` が呼ばれた回数です。
    private(set) var cancelCallCount = 0
    /// `dismissBatchResult()` が呼ばれた回数です。
    private(set) var dismissCallCount = 0
    /// 現在のストリーム配信先です。
    private var continuation: AsyncStream<SessionRoadRegulationBatchImportSnapshot>.Continuation?

    /// 初期スナップショットを指定して生成します。
    ///
    /// 責務: 初期状態スナップショットを設定して Fake を初期化します。
    /// - Parameter initialSnapshot: 初期の `currentSnapshot`。
    init(initialSnapshot: SessionRoadRegulationBatchImportSnapshot = .idle) {
        self.currentSnapshot = initialSnapshot
    }

    /// 責務: 購読開始を記録し、必要時は先頭スナップショットを送出するストリームを返します。
    func observeSnapshots() -> AsyncStream<SessionRoadRegulationBatchImportSnapshot> {
        observeCallCount += 1
        continuation?.finish()
        let initial = yieldsCurrentSnapshotOnObserve ? currentSnapshot : nil
        return AsyncStream { continuation in
            self.continuation = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.terminatedStreamCount += 1
                }
            }
            if let initial {
                continuation.yield(initial)
            }
        }
    }

    /// 責務: 一括取得開始の呼び出しを記録します。
    func startBatchImport(prefectures: [JapanesePrefectureCode]) {
        startedPrefecturesHistory.append(prefectures)
    }

    /// 責務: 再試行の呼び出しを記録します。
    func retryRemainingBatchImport() {
        retryCallCount += 1
    }

    /// 責務: 中止の呼び出しを記録します。
    func cancelBatchImport() {
        cancelCallCount += 1
    }

    /// 責務: 結果閉じの呼び出しを記録し、待機状態へ戻します。
    func dismissBatchResult() {
        dismissCallCount += 1
        currentSnapshot = .idle
    }

    /// 責務: 新しいスナップショットを `currentSnapshot` に反映し、購読中のストリームへ流します。
    func emit(_ snapshot: SessionRoadRegulationBatchImportSnapshot) {
        currentSnapshot = snapshot
        continuation?.yield(snapshot)
    }

    /// 責務: 購読中のストリームを完了させます。
    func finishStream() {
        continuation?.finish()
        continuation = nil
    }
}
