/// 接続セッションをアカウント単位で永続化し取得します。
@MainActor
public protocol ConnectionSessionRepository {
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

    /// 終了済みセッションの走行KPIをアカウント境界付きで非破壊保存します。
    ///
    /// 責務: 指定アカウントが所有する終了済みかつKPI未保存のセッションに限り走行KPIを原子的に保存し、更新後セッションを返します。
    /// - Parameters:
    ///   - kpi: 保存する走行KPI。
    ///   - sessionID: 更新対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    /// - Returns: 更新が適用された最新セッション。対象不在・他アカウント・未終了・既にKPI保存済みの場合は `nil`。
    /// - Throws: 永続化を完了できない場合の保存先エラー。
    func saveDrivingKPI(
        _ kpi: ConnectionSessionDrivingKPI,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession?

    /// 終了済みセッションの取得負荷要約をローカル専用で非破壊保存します。
    ///
    /// 責務: 指定アカウントが所有する終了済みかつ負荷要約未保存のセッションに限り、CloudKit再公開フラグを立てずローカルへ保存します。
    /// - Parameters:
    ///   - summary: 保存する取得負荷要約。
    ///   - sessionID: 更新対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    /// - Returns: 更新が適用された最新セッション。対象不在・他アカウント・未終了・既に負荷要約保存済みの場合は `nil`。
    /// - Throws: 永続化を完了できない場合の保存先エラー。
    func saveAcquisitionLoadSummary(
        _ summary: ConnectionSessionAcquisitionLoadSummary,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession?
}

/// 既存の接続セッションRepository実装へユーザー停止確認保存の互換動作を提供します。
@MainActor
extension ConnectionSessionRepository {
    /// 互換実装では `save(_:)` 経由で停止確認結果を保存します。
    ///
    /// 責務: 既存テスト実装へユーザー操作停止の保存処理を提供します。
    /// - Parameter session: 確認対象の接続セッション。
    /// - Returns: `.userInitiated` を反映した接続セッション。
    /// - Throws: 状態不正または保存失敗時のエラー。
    public func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession {
        guard session.endedAt != nil, session.needsStopReview else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        var reviewed = session
        reviewed.stopReviewDecision = .userInitiated
        try save(reviewed)
        return reviewed
    }

    /// 互換実装では所有セッションを検索し、終了済みかつKPI未保存のときだけ `save(_:)` 経由で保存します。
    ///
    /// 責務: 既存テスト実装を破壊せず、未終了・他アカウント・既存KPI上書きを防ぐ互換動作を提供します。
    /// - Parameters:
    ///   - kpi: 保存する走行KPI。
    ///   - sessionID: 更新対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    /// - Returns: 更新を保存できた場合は更新後セッション、条件を満たさない場合は `nil`。
    /// - Throws: 読込または保存に失敗した場合のエラー。
    public func saveDrivingKPI(
        _ kpi: ConnectionSessionDrivingKPI,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        guard var target = try sessions(for: accountIdentifier).first(where: { $0.id == sessionID }),
              target.endedAt != nil,
              target.drivingKPI == nil else {
            return nil
        }
        target.drivingKPI = kpi
        try save(target)
        return target
    }

    /// 互換実装では所有セッションを検索し、終了済みかつ負荷要約未保存のときだけ `save(_:)` 経由で保存します。
    ///
    /// 責務: 既存テスト実装を破壊せず、未終了・他アカウント・既存負荷要約上書きを防ぐ互換動作を提供します。
    /// - Parameters:
    ///   - summary: 保存する取得負荷要約。
    ///   - sessionID: 更新対象の接続セッションID。
    ///   - accountIdentifier: セッションを所有するAppleアカウント識別子。
    /// - Returns: 更新を保存できた場合は更新後セッション、条件を満たさない場合は `nil`。
    /// - Throws: 読込または保存に失敗した場合のエラー。
    public func saveAcquisitionLoadSummary(
        _ summary: ConnectionSessionAcquisitionLoadSummary,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        guard var target = try sessions(for: accountIdentifier).first(where: { $0.id == sessionID }),
              target.endedAt != nil,
              target.acquisitionLoadSummary == nil else {
            return nil
        }
        target.acquisitionLoadSummary = summary
        try save(target)
        return target
    }
}
