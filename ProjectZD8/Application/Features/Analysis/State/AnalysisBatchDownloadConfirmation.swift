import Foundation
import ZD8Domain

/// 一括ダウンロード開始前にユーザー確認アラートへ提示する対象件数と推定合計容量です。
nonisolated struct AnalysisBatchDownloadConfirmation: Equatable, Sendable {
    /// ダウンロード対象の車両識別子です。
    let vehicleID: VehicleID
    /// 未ダウンロード件数・対象セッション ID 一覧・推定合計バイト数です。
    let estimate: BatchRawDownloadEstimate

    /// 確認アラートで提示する対象セッション件数です。
    var targetSessionCount: Int { estimate.totalCount }
    /// 確認アラートで提示する推定合計バイト数です。
    var totalEstimatedBytes: Int64 { estimate.totalEstimatedBytes }
}
