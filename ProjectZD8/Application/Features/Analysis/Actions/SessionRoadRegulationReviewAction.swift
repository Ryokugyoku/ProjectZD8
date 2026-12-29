import Foundation
import ZD8Domain

/// 解析画面の交通規制の照合への操作です。
enum SessionRoadRegulationReviewAction: Equatable {
    /// サインイン中のアカウントが変わりました(サインアウトでは `nil`)。
    case accountIdentifierChanged(String?)
    /// 照合を始められるかどうかが変わりました(画面ルートが `onChange(initial: true)` で送ります)。
    case readinessChanged(ConnectionSessionID, SessionRoadRegulationReviewReadiness)
    /// 交通規制データセットが更新または削除されました。
    case regulationDatasetsChanged
    /// 一覧の絞り込みを選びました。
    case filterChanged(SessionRoadRegulationReviewFilter)
    /// 一覧の行を選びました(同じ行をもう一度選ぶと解除します)。
    case rowSelected(Int)
    /// 失敗した照合の再試行が求められました。
    case retryRequested
    /// 通過未取得・要更新都道府県の一括取得／更新が求められました。
    case batchImportRequested
    /// 失敗停止中の残余都道府県の一括取得再試行が求められました。
    case batchRetryRequested
    /// 実行中の一括取得の中止が求められました。
    case batchCancelRequested
    /// 一括取得の完了・失敗表示を閉じることが求められました。
    case batchResultDismissed
    /// 指定セッションの照合表示が閉じられました（ID一致時のみクリーンアップします）。
    case sessionHidden(ConnectionSessionID)
    /// 照合の表示を閉じました。
    case dismissed
}
