import Foundation
import ZD8Domain

extension FetchSessionDrivingEnvironmentUseCase {
    /// 並列ダウンロード 1 件の終了区分です。
    private enum CloudRestoreOutcome: Sendable {
        /// 新規にローカルへ保存しました。
        case downloaded
        /// リモート不在または単一セッション削除のためスキップしました。
        case skipped
        /// アカウント削除活性中に親セッション不在へ到達しました。
        case accountDeletionInterrupted(any Error)
        /// 非キャンセルエラーで失敗しました。
        case failed(any Error)
    }

    /// ローカル既取得スナップショットがアップロード保留中の場合に WeatherKit を呼ばず CloudKit へ再送します。
    ///
    /// 責務: 削除確認とローカルスナップショット存在確認の後に、未同期分のみ遠隔ストアへ補完送信します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    func syncPendingRemoteSnapshot(sessionID: ConnectionSessionID, accountIdentifier: String) async {
        guard await validateActiveAccount(accountIdentifier), !Task.isCancelled else {
            return
        }
        do {
            let deletionStatus = try await resolveDeletedSessionStatus(
                sessionID: sessionID,
                accountIdentifier: accountIdentifier
            )
            guard deletionStatus == .notDeleted,
                  case let .found(snapshot) = loadLocalSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) else {
                return
            }
            try await syncPendingRemoteIfNeeded(snapshot)
        } catch {
            // 保留再送の失敗は次回同期へ持ち越し、既存のローカル保存データを損なわない
        }
    }

    /// 削除墓石の再照会を行わずに、ローカル未保持セッションの環境データを CloudKit から復元します。
    ///
    /// 責務: 一括同期から墓石除外済みで呼ばれる前提の専用パスとして、GRDB 既取得確認後に CloudKit のみから復元します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 復元済みスナップショット、または利用不能理由。
    func restoreRemoteIfMissing(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async -> SessionEnvironmentWeatherResult {
        guard await validateActiveAccount(accountIdentifier) else {
            return .unavailable(.sessionNotFound)
        }
        if Task.isCancelled {
            return .unavailable(.offlineOrFailed)
        }
        do {
            switch loadLocalSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) {
            case .found(let snapshot):
                return .available(snapshot)
            case .storageUnavailable:
                return .unavailable(.storageUnavailable)
            case .notFound:
                break
            }
            if let remote = try await restoreRemoteSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) {
                return .available(remote)
            }
            return .unavailable(.notFetchedYet)
        } catch {
            return .unavailable(Self.mapUnavailableReason(error))
        }
    }

    /// WeatherKit を一切呼ばずに、保留アップロード再送と CloudKit 既取得データの差分ダウンロードを行います。
    ///
    /// 責務: 自動気象取得設定の ON/OFF に関わらず、保留再送とローカル未保持かつ遠隔存在セッションの一括復元を実行します。
    /// - Parameters:
    ///   - accountIdentifier: 同期対象の Apple アカウント識別子。
    ///   - restoreSession: 1 セッション復元を重複排除ローダーへ委譲する任意クロージャ。
    /// - Returns: 新規にローカル保存された件数と、部分失敗時の最初の非キャンセルエラー。
    /// - Throws: `CancellationError`、削除墓石・一覧照会失敗、またはローカル永続化エラー。
    func synchronizeCloudSnapshots(
        for accountIdentifier: String,
        restoreSession: (@Sendable (ConnectionSessionID, String) async throws -> DrivingEnvironmentSnapshot?)? = nil
    ) async throws -> (downloadedCount: Int, firstError: (any Error)?) {
        guard await validateActiveAccount(accountIdentifier) else {
            return (0, nil)
        }
        try Task.checkCancellation()
        let deletedIDs = try await deletionPort.deletedSessionIDs(for: accountIdentifier)
        try purgeDeletedLocalSnapshots(deletedIDs, accountIdentifier: accountIdentifier)

        let initialError = try await retryPendingRemoteUploads(deletedIDs, accountIdentifier: accountIdentifier)
        try Task.checkCancellation()
        guard await validateActiveAccount(accountIdentifier) else {
            return (0, initialError)
        }
        let remoteIDs = try await remoteStore.remoteSessionIDs(for: accountIdentifier)
        let missingLocalIDs = try repository.endedSessionIDsWithoutSnapshot(for: accountIdentifier)
        let targets = missingLocalIDs.filter { remoteIDs.contains($0) && !deletedIDs.contains($0) }
        return try await downloadMissingSnapshots(
            targets,
            accountIdentifier: accountIdentifier,
            initialError: initialError,
            restoreSession: restoreSession
        )
    }

    /// 差分対象セッションを同時実行数上限 4 のスライディングウィンドウで並列復元します。
    ///
    /// 責務: `CancellationError` の即時伝播、削除進行時の安全中断、および部分失敗の記録と継続を制御します。
    /// - Parameters:
    ///   - targets: ダウンロード対象のセッション識別子配列。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - initialError: 保留アップロード再送で先行発生していたエラー。
    ///   - restoreSession: 1 セッション復元処理の任意委譲先。
    /// - Returns: ダウンロード完了件数と最初の非キャンセルエラー。
    private func downloadMissingSnapshots(
        _ targets: [ConnectionSessionID],
        accountIdentifier: String,
        initialError: (any Error)?,
        restoreSession: (@Sendable (ConnectionSessionID, String) async throws -> DrivingEnvironmentSnapshot?)?
    ) async throws -> (downloadedCount: Int, firstError: (any Error)?) {
        guard !targets.isEmpty else {
            return (0, initialError)
        }
        let maxConcurrency = 4
        var downloadedCount = 0
        var firstError = initialError
        return try await withThrowingTaskGroup(of: CloudRestoreOutcome.self) { group in
            var nextIndex = 0
            let initialCount = min(maxConcurrency, targets.count)
            while nextIndex < initialCount {
                let sessionID = targets[nextIndex]
                nextIndex += 1
                group.addTask {
                    try await performSingleCloudRestore(
                        sessionID: sessionID,
                        accountIdentifier: accountIdentifier,
                        restoreSession: restoreSession
                    )
                }
            }
            while let outcome = try await group.next() {
                let shouldStop = applyCloudRestoreOutcome(
                    outcome,
                    downloadedCount: &downloadedCount,
                    firstError: &firstError
                )
                if shouldStop {
                    group.cancelAll()
                    break
                }
                if nextIndex < targets.count {
                    let sessionID = targets[nextIndex]
                    nextIndex += 1
                    group.addTask {
                        try await performSingleCloudRestore(
                            sessionID: sessionID,
                            accountIdentifier: accountIdentifier,
                            restoreSession: restoreSession
                        )
                    }
                }
            }
            return (downloadedCount, firstError)
        }
    }

    /// 1 セッションのクラウド復元を実行し、結果区分へ分類します。
    ///
    /// 責務: `CancellationError` は即座に再送出し、`.invalidSession` はアカウント削除活性と単一削除を区別します。
    private func performSingleCloudRestore(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        restoreSession: (@Sendable (ConnectionSessionID, String) async throws -> DrivingEnvironmentSnapshot?)?
    ) async throws -> CloudRestoreOutcome {
        do {
            try await ensureActiveNotCancelled(accountIdentifier)
            let snapshot: DrivingEnvironmentSnapshot?
            if let restoreSession {
                snapshot = try await restoreSession(sessionID, accountIdentifier)
            } else {
                snapshot = try await restoreRemoteSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier)
            }
            return snapshot == nil ? .skipped : .downloaded
        } catch is CancellationError {
            throw CancellationError()
        } catch DrivingEnvironmentError.invalidSession {
            if await deletionPort.isAccountDeletionActive(for: accountIdentifier) {
                return .accountDeletionInterrupted(DrivingEnvironmentError.invalidSession)
            }
            return .skipped
        } catch {
            return .failed(error)
        }
    }

    /// 並列ダウンロードの 1 件結果を件数と最初のエラーへ反映し、中断要否を返します。
    ///
    /// 責務: アカウント削除進行中の割り込み時のみ `true` を返してグループ全体を早期停止させます。
    private func applyCloudRestoreOutcome(
        _ outcome: CloudRestoreOutcome,
        downloadedCount: inout Int,
        firstError: inout (any Error)?
    ) -> Bool {
        switch outcome {
        case .downloaded:
            downloadedCount += 1
            return false
        case .skipped:
            return false
        case let .accountDeletionInterrupted(error):
            if firstError == nil { firstError = error }
            return true
        case let .failed(error):
            if firstError == nil { firstError = error }
            return false
        }
    }
}
