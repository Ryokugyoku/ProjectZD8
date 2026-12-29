import Foundation
import ZD8Domain

/// セッション単位の解析中間キャッシュ再利用可否を判定するための指紋です。
nonisolated struct AnalysisSessionFingerprint: Codable, Equatable, Hashable, Sendable {
    /// セッションの安定識別子です。
    let sessionID: ConnectionSessionID
    /// セッション終了日時です。
    let endedAt: Date?
    /// セッション終了理由です。
    let endReason: ConnectionSessionEndReason?
    /// 中断確認のユーザー判定結果です。
    let stopReviewDecision: ConnectionSessionStopReviewDecision?
    /// 車両情報の最終更新日時です。
    let vehicleUpdatedAt: Date?
    /// 記録された走行距離（km）です。
    let recordedDistanceKilometers: Double?
    /// Raw ログ件数です。
    let rawRecordCount: Int64
    /// Raw ログの端末内保管状態です。
    let rawLocalState: ConnectionSessionLocalRawState
    /// 走行環境スナップショット取得日時です。
    let environmentFetchedAt: Date?
    /// 走行環境スナップショットのサンプル件数です。
    let environmentSampleCount: Int
    /// 位置標高サンプル件数です。
    let elevationSampleCount: Int
    /// セッション Raw に出現する PID 群の解決済み定義ダイジェストです。
    let definitionDigest: UInt64
    /// 車両の手動採用元設定全量のダイジェストです。
    let metricPreferencesDigest: UInt64

    /// セッション概要・走行環境・標高サンプル数・定義/採用元ダイジェストから指紋を生成します。
    ///
    /// 責務: Raw 再読込や時系列再デコードが必要となる状態変化を漏れなく指紋へ固定します。
    init(
        session: ConnectionSession,
        snapshot: DrivingEnvironmentSnapshot?,
        elevationSampleCount: Int,
        definitionDigest: UInt64 = 0,
        metricPreferencesDigest: UInt64 = 0
    ) {
        self.sessionID = session.id
        self.endedAt = session.endedAt
        self.endReason = session.endReason
        self.stopReviewDecision = session.stopReviewDecision
        self.vehicleUpdatedAt = session.vehicleUpdatedAt
        self.recordedDistanceKilometers = session.recordedDistanceKilometers
        self.rawRecordCount = session.rawLogSummary.recordCount
        self.rawLocalState = session.rawLogSummary.localState
        self.environmentFetchedAt = snapshot?.fetchedAt
        self.environmentSampleCount = snapshot?.samples.count ?? 0
        self.elevationSampleCount = max(0, elevationSampleCount)
        self.definitionDigest = definitionDigest
        self.metricPreferencesDigest = metricPreferencesDigest
    }
}
