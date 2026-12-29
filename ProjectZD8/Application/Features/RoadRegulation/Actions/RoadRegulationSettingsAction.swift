import Foundation
import ZD8Domain

/// 交通規制データの管理画面から送る操作です。
enum RoadRegulationSettingsAction: Equatable {
    /// 画面が表示された。
    case appeared
    /// 「更新を確認」が押された。
    case checkUpdatesRequested
    /// 都道府県の取得・更新が押された。
    case downloadRequested(JapanesePrefectureCode)
    /// 取得中の中止が押された。
    case cancelRequested
    /// 更新がある都道府県の一括更新が押された。
    case batchUpdateRequested
    /// 一括取り込みの部分失敗から残りの再試行が押された。
    case batchRetryRequested
    /// 一括取り込みの完了・失敗表示が閉じられた。
    case batchErrorDismissed
    /// 都道府県の削除が押された(確認前)。
    case removeRequested(JapanesePrefectureCode)
    /// 削除の確認で「削除」が選ばれた。
    case removeConfirmed
    /// 削除の確認が取り消された。
    case removeCancelled
    /// 表示中のエラーが閉じられた。
    case errorDismissed
}
