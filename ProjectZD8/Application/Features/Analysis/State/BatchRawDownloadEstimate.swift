import Foundation
import ZD8Domain

/// 一括ダウンロード開始前に確認アラートへ提示する対象件数と推定容量の見積り結果です。
nonisolated struct BatchRawDownloadEstimate: Equatable, Sendable {
    /// 未ダウンロードかつ有効な対象セッションの一覧です。
    let targetSessionIDs: [ConnectionSessionID]
    /// 対象セッションの合計推定データ容量（バイト数）です。
    let totalEstimatedBytes: Int64

    /// 対象セッションが存在しない空の見積りです。
    static let empty = BatchRawDownloadEstimate(targetSessionIDs: [], totalEstimatedBytes: 0)

    /// 対象セッションの合計件数です。
    var totalCount: Int { targetSessionIDs.count }

    /// ダウンロード対象が 0 件かどうかを返します。
    var isEmpty: Bool { targetSessionIDs.isEmpty }

    /// 対象セッション一覧と合計推定バイト数を固定して生成します。
    ///
    /// 責務: 確認アラートおよび残件数再集計で利用する不変の見積り値を構成します。
    /// - Parameters:
    ///   - targetSessionIDs: 未ダウンロードかつ有効な対象セッション ID 一覧。
    ///   - totalEstimatedBytes: 合計推定データ容量（負値は 0 に丸めます）。
    init(targetSessionIDs: [ConnectionSessionID], totalEstimatedBytes: Int64) {
        self.targetSessionIDs = targetSessionIDs
        self.totalEstimatedBytes = max(0, totalEstimatedBytes)
    }
}
