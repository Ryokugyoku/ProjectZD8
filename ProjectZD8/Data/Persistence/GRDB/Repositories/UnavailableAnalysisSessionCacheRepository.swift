import Foundation
import ZD8Domain

/// 解析キャッシュ用SQLite接続を準備できない場合に使用するno-opフォールバック実装です。
///
/// 永続キャッシュは派生データであり、DB準備失敗時でも解析機能自体の実行を阻害しないよう
/// 全読込は空辞書または `nil` を返し、全書込・削除は何も行わず正常終了します。
nonisolated struct UnavailableAnalysisSessionCacheRepository: AnalysisSessionCachePort {
    /// 利用不能フォールバックを生成します。
    ///
    /// 責務: 永続キャッシュ無効状態の `AnalysisSessionCachePort` 実装を構築します。
    init() {}

    /// 常に空辞書を返します。
    ///
    /// 責務: 永続キャッシュ不在時に全体解析ハブを通常Rawデコード経路へフォールバックさせます。
    func loadWorkspaceSessions(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws -> [ConnectionSessionID: AnalysisWorkspaceCachePayload] {
        [:]
    }

    /// 何も保存せず正常終了します。
    ///
    /// 責務: DB未準備時のキャッシュ保存要求を安全に無視します。
    func upsertWorkspaceSessions(
        _ sessions: [AnalysisWorkspaceCachePayload],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws {}

    /// 常に `nil` を返します。
    ///
    /// 責務: 永続キャッシュ不在時に単一セッション解析を通常Rawデコード経路へフォールバックさせます。
    func loadSingleSessionAnalysis(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        schemaVersion: Int,
        expectedCacheKeyDigest: String
    ) async throws -> Data? {
        nil
    }

    /// 何も保存せず正常終了します。
    ///
    /// 責務: DB未準備時の単一セッションキャッシュ保存要求を安全に無視します。
    func saveSingleSessionAnalysis(
        _ payloadData: Data,
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        schemaVersion: Int,
        cacheKeyDigest: String
    ) async throws {}

    /// 何も削除せず正常終了します。
    ///
    /// 責務: DB未準備時のセッション指定キャッシュ削除要求を安全に無視します。
    func deleteCaches(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) async throws {}

    /// 何も削除せず正常終了します。
    ///
    /// 責務: DB未準備時のアカウント全キャッシュ削除要求を安全に無視します。
    func deleteAllCaches(for accountIdentifier: String) async throws {}
}
