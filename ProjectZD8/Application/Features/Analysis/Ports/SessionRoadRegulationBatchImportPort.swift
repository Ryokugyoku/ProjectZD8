import Foundation
import ZD8Domain

/// 解析画面から交通規制データの一括取得・再試行・中止を要求し、進行状態を購読する狭いポートです。
///
/// `App/Composition` のアダプターが `RoadRegulationSettingsModel` で実装し、
/// `Analysis` 層と `RoadRegulation` 層の直接依存を遮断します。
@MainActor
protocol SessionRoadRegulationBatchImportPort {
    /// 現在の一括取得状態スナップショットです。
    var currentSnapshot: SessionRoadRegulationBatchImportSnapshot { get }

    /// 一括取得状態の変化を購読するストリームを返します。
    ///
    /// 責務: 購読開始時の最新スナップショットおよびその後の状態変化を順次送出します。
    /// - Returns: 状態スナップショットの非同期ストリーム。
    func observeSnapshots() -> AsyncStream<SessionRoadRegulationBatchImportSnapshot>

    /// 指定された都道府県群の一括取得（または更新）を開始します。
    ///
    /// 責務: 対象県を所有側の一括取り込みキューへ渡し、進行状態は購読ストリーム経由で返します。
    /// - Parameter prefectures: 取得または更新する都道府県コード一覧。
    func startBatchImport(prefectures: [JapanesePrefectureCode])

    /// 失敗停止中の残余都道府県について一括取得を再試行します。
    ///
    /// 責務: 所有側が保持する未完了の残余県リストでキューを再開します。
    func retryRemainingBatchImport()

    /// 実行中の一括取得を中止します。
    ///
    /// 責務: 進行中タスクの取り消しと一時ファイル掃除を所有側へ要求します。
    func cancelBatchImport()

    /// 完了通知または失敗表示を閉じて待機状態へ戻します。
    ///
    /// 責務: 実行中でない結果表示を閉じるよう所有側へ要求します。
    func dismissBatchResult()
}
