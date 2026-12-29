import Foundation
import ZD8Domain

/// 解析画面の一括取得ポート(`SessionRoadRegulationBatchImportPort`)を `RoadRegulationSettingsModel` へ橋渡しするアダプターです。
///
/// `Analysis` 層が `RoadRegulation` 層の具象型へ直接依存しないよう `App/Composition` に置き、
/// 進行段階とエラーを文言キーへ変換したスナップショットとして購読ストリームへ流します。
@MainActor
final class RoadRegulationBatchImportAdapter: SessionRoadRegulationBatchImportPort {
    /// 交通規制データの一括取り込み・排他制御を所有する設定モデルです。
    private let settingsModel: RoadRegulationSettingsModel

    /// 橋渡し対象の設定モデルを指定して生成します。
    ///
    /// 責務: `RoadRegulationSettingsModel` への参照を保持し、操作要求と状態購読を中継します。
    /// - Parameter settingsModel: 所有側の一括取り込みモデル。
    init(settingsModel: RoadRegulationSettingsModel) {
        self.settingsModel = settingsModel
    }

    /// 現在の一括取得状態スナップショットです。
    var currentSnapshot: SessionRoadRegulationBatchImportSnapshot {
        Self.snapshot(from: settingsModel.state.batchImport)
    }

    /// 一括取得状態の変化を購読するストリームを返します。
    ///
    /// 責務: 設定モデルの `batchImportUpdates` を `SessionRoadRegulationBatchImportSnapshot` へ写像して配信し、
    /// 購読終了時に中継タスクを確実にキャンセルします。
    /// - Returns: 状態スナップショットの非同期ストリーム。
    func observeSnapshots() -> AsyncStream<SessionRoadRegulationBatchImportSnapshot> {
        let updates = settingsModel.batchImportUpdates
        return AsyncStream { continuation in
            let forwardTask = Task { @MainActor in
                for await batchState in updates {
                    guard !Task.isCancelled else { break }
                    continuation.yield(Self.snapshot(from: batchState))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                forwardTask.cancel()
            }
        }
    }

    /// 指定された都道府県群の一括取得（または更新）を開始します。
    ///
    /// 責務: 対象県を `RoadRegulationSettingsModel.startBatchImport(prefectures:)` へ渡します。
    /// - Parameter prefectures: 取得または更新する都道府県コード一覧。
    func startBatchImport(prefectures: [JapanesePrefectureCode]) {
        settingsModel.startBatchImport(prefectures: prefectures)
    }

    /// 失敗停止中の残余都道府県について一括取得を再試行します。
    ///
    /// 責務: 設定モデルへ `.batchRetryRequested` を送出して残余県の再試行を始めます。
    func retryRemainingBatchImport() {
        settingsModel.send(.batchRetryRequested)
    }

    /// 実行中の一括取得を中止します。
    ///
    /// 責務: 設定モデルへ `.cancelRequested` を送出して実タスク停止と一時ファイル掃除を起動します。
    func cancelBatchImport() {
        settingsModel.send(.cancelRequested)
    }

    /// 完了通知または失敗表示を閉じて待機状態へ戻します。
    ///
    /// 責務: 設定モデルへ `.batchErrorDismissed` を送出して待機状態へ戻します。
    func dismissBatchResult() {
        settingsModel.send(.batchErrorDismissed)
    }

    /// `RoadRegulationBatchImportState` を `Analysis` 層向けの狭いスナップショットへ変換します。
    ///
    /// 責務: 段階およびエラーを `RoadRegulationSettingsTextKeys` で文言キー文字列へ写し、`RoadRegulation` 具象型を遮断します。
    /// - Parameters:
    ///   - state: 設定モデル側の一括取り込み状態。
    ///   - settingsKeys: 単県の段階・エラーをキー化する変換器。
    /// - Returns: `Analysis` 層向けのスナップショット。
    static func snapshot(
        from state: RoadRegulationBatchImportState,
        settingsKeys: RoadRegulationSettingsTextKeys = .init()
    ) -> SessionRoadRegulationBatchImportSnapshot {
        let mappedPhase: SessionRoadRegulationBatchImportSnapshot.Phase
        switch state.phase {
        case .idle:
            mappedPhase = .idle
        case .fetchingCatalog:
            mappedPhase = .fetchingCatalog
        case let .importing(prefecture, detail):
            mappedPhase = .importing(prefecture: prefecture, detailKey: settingsKeys.phaseKey(for: detail))
        case .cancelling:
            mappedPhase = .cancelling
        case let .partiallyFailed(failedPrefecture, error):
            mappedPhase = .partiallyFailed(
                failedPrefecture: failedPrefecture,
                errorKey: settingsKeys.errorKey(for: error)
            )
        case let .completed(completedCount):
            mappedPhase = .completed(completedCount: completedCount)
        }
        return SessionRoadRegulationBatchImportSnapshot(
            phase: mappedPhase,
            targetPrefectures: state.targetPrefectures,
            completedPrefectures: state.completedPrefectures,
            remainingPrefectures: state.remainingPrefectures,
            overallProgress: state.overallProgress
        )
    }
}
