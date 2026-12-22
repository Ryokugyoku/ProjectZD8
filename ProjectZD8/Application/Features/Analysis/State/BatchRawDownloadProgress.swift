import Foundation
import ZD8Domain

/// 一括ダウンロードの実行進捗を表す値です。
nonisolated struct BatchRawDownloadProgress: Equatable, Sendable {
    /// 開始時点で確定した総対象セッション件数です。
    let totalCount: Int
    /// 復元完了または対象外スキップで終了したセッション件数です。
    let completedCount: Int
    /// ダウンロードまたは復元検証に失敗したセッション件数です。
    let failedCount: Int
    /// 現在処理中のセッション識別子です。全体完了時は `nil` です。
    let currentSessionID: ConnectionSessionID?
    /// 現在処理中セッションの進捗率（`0.0...1.0`）です。
    let currentSessionFraction: Double
    /// 一括ダウンロード全体の正規化進捗率（`0.0...1.0`）です。
    let overallFraction: Double

    /// 進捗値を `0.0...1.0` 範囲へ正規化して生成します。
    ///
    /// 責務: UI バナーへ安全に表示できる境界正規化済みの進捗スナップショットを構成します。
    /// - Parameters:
    ///   - totalCount: 対象セッション総件数。
    ///   - completedCount: 成功・スキップ完了件数。
    ///   - failedCount: 失敗件数。
    ///   - currentSessionID: 処理中セッション ID。全体完了時は `nil`。
    ///   - currentSessionFraction: 現在セッションの進捗率。
    ///   - overallFraction: 全体進捗率。
    init(
        totalCount: Int,
        completedCount: Int,
        failedCount: Int,
        currentSessionID: ConnectionSessionID?,
        currentSessionFraction: Double,
        overallFraction: Double
    ) {
        self.totalCount = max(0, totalCount)
        self.completedCount = max(0, completedCount)
        self.failedCount = max(0, failedCount)
        self.currentSessionID = currentSessionID
        self.currentSessionFraction = min(max(currentSessionFraction, 0), 1)
        self.overallFraction = min(max(overallFraction, 0), 1)
    }
}
