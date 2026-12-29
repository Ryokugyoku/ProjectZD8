import Foundation
import ZD8Domain

/// 解析結果の端末ローカル永続キャッシュを読み書き・削除するためのポートです。
nonisolated protocol AnalysisSessionCachePort: Sendable {
    /// 指定セッション群の全体解析ハブキャッシュを一括で読み込みます。
    ///
    /// 責務: 指定アカウント・スキーマ版に一致するセッションキャッシュをチャンク読込で復元し、
    /// 破損行や版不一致行を破棄した上で有効エントリのみを返します。
    /// - Parameters:
    ///   - sessionIDs: 取得対象の接続セッション識別子配列。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - schemaVersion: 期待するキャッシュスキーマ版。
    /// - Returns: 復元に成功したセッション識別子ごとのキャッシュペイロード辞書。
    func loadWorkspaceSessions(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws -> [ConnectionSessionID: AnalysisWorkspaceCachePayload]

    /// 指定セッション群の全体解析ハブキャッシュを保存・更新します。
    ///
    /// 責務: 親接続セッションの所有アカウント一致を検証した上で、
    /// ペイロードを圧縮して永続テーブルへ保存または更新します。
    /// - Parameters:
    ///   - sessions: 保存対象のキャッシュペイロード配列。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - schemaVersion: 保存するキャッシュスキーマ版。
    func upsertWorkspaceSessions(
        _ sessions: [AnalysisWorkspaceCachePayload],
        accountIdentifier: String,
        schemaVersion: Int
    ) async throws

    /// 単一セッション解析のスナップショットキャッシュを読み込みます。
    ///
    /// 責務: アカウント・スキーマ版・キーダイジェストが一致するキャッシュを展開して返し、
    /// 不一致や破損時は該当行を破棄して `nil` を返します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - schemaVersion: 期待するキャッシュスキーマ版。
    ///   - expectedCacheKeyDigest: 期待するキャッシュ無効化キーダイジェスト。
    /// - Returns: 展開済みの非圧縮ペイロード。未保存・不一致・破損時は `nil`。
    func loadSingleSessionAnalysis(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        schemaVersion: Int,
        expectedCacheKeyDigest: String
    ) async throws -> Data?

    /// 単一セッション解析のスナップショットキャッシュを保存します。
    ///
    /// 責務: 圧縮後サイズが上限を超える場合は保存をスキップし、
    /// 上限内であれば親セッション所有者を検証して保存後にLRU剪定を実行します。
    /// - Parameters:
    ///   - payloadData: LZFSE圧縮前のシリアライズ済みスナップショットデータ。
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - schemaVersion: 保存するキャッシュスキーマ版。
    ///   - cacheKeyDigest: キャッシュ無効化判定用の決定論的キーダイジェスト。
    func saveSingleSessionAnalysis(
        _ payloadData: Data,
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        schemaVersion: Int,
        cacheKeyDigest: String
    ) async throws

    /// 指定セッション群の両キャッシュを削除します。
    ///
    /// 責務: 指定アカウントが所有する全体解析ハブ・単一セッション双方のキャッシュ行を削除します。
    /// - Parameters:
    ///   - sessionIDs: 削除対象の接続セッション識別子配列。
    ///   - accountIdentifier: 所有アカウント識別子。
    func deleteCaches(
        for sessionIDs: [ConnectionSessionID],
        accountIdentifier: String
    ) async throws

    /// 指定アカウントに紐づく全解析キャッシュを削除します。
    ///
    /// 責務: 指定アカウントが所有する全体解析ハブ・単一セッション双方の全キャッシュ行を削除します。
    /// - Parameter accountIdentifier: 所有アカウント識別子。
    func deleteAllCaches(for accountIdentifier: String) async throws
}
