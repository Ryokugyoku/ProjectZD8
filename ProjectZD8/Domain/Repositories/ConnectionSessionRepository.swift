/// 接続セッションをアカウント単位で永続化し取得します。
protocol ConnectionSessionRepository {
    /// セッションの現在内容を新規保存または更新します。
    ///
    /// 責務: 1件の接続セッションを安定ID単位で永続化します。
    /// - Parameter session: 保存するセッションの現在内容。
    /// - Throws: 永続化を完了できない場合の保存先エラー。
    func save(_ session: ConnectionSession) throws

    /// 指定アカウントに属するセッションを新しい順で取得します。
    ///
    /// 責務: 1件のアカウント識別子に属する接続履歴を開始日時の降順で返します。
    /// - Parameter accountIdentifier: 取得対象のAppleアカウント識別子。
    /// - Returns: 開始日時が新しい順の接続セッション一覧。
    /// - Throws: 永続化済み履歴を取得できない場合の保存先エラー。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession]

    /// ユーザー操作停止の確認結果を保存し、再公開待ちフラグを立てた最新セッションを返します。
    ///
    /// 責務: 中断された終了済みセッションの停止確認結果を原子的に保存します。
    /// - Parameter session: 確認対象の接続セッション。
    /// - Returns: 確認結果反映後の最新接続セッション。
    /// - Throws: 対象不在、状態不正、または永続化失敗時のエラー。
    func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession
}

/// 既存の接続セッションRepository実装へユーザー停止確認保存の互換動作を提供します。
extension ConnectionSessionRepository {
    /// 互換実装では `save(_:)` 経由で停止確認結果を保存します。
    ///
    /// 責務: 既存テスト実装へユーザー操作停止の保存処理を提供します。
    /// - Parameter session: 確認対象の接続セッション。
    /// - Returns: `.userInitiated` を反映した接続セッション。
    /// - Throws: 状態不正または保存失敗時のエラー。
    func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession {
        guard session.endedAt != nil, session.needsStopReview else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        var reviewed = session
        reviewed.stopReviewDecision = .userInitiated
        try save(reviewed)
        return reviewed
    }
}
