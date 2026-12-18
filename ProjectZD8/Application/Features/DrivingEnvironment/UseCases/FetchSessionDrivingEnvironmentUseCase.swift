import Foundation

/// 走行セッションの気象・環境データを取得し、GRDB および CloudKit へ永続化するユースケースです。
///
/// 閲覧時の無駄な通信や二重取得を防ぐため、GRDB・CloudKit の既取得確認、設定確認、
/// 削除墓石除外、全必須地点成功時のみの原子的保存を厳守します。
nonisolated struct FetchSessionDrivingEnvironmentUseCase: Sendable {
    /// 削除墓石の照会結果です。
    private enum DeletedCheckStatus: Equatable {
        /// 削除されていない。
        case notDeleted
        /// 削除済み墓石に含まれていた。
        case deleted
        /// 通信エラー等で墓石の照会に失敗した。
        case lookupFailed
    }

    /// ローカル GRDB からの読込結果です。
    private enum LocalLookupResult {
        /// 保存済みスナップショットが見つかった。
        case found(DrivingEnvironmentSnapshot)
        /// ローカルには保存されていない。
        case notFound
        /// ローカル永続化先が利用できない。
        case storageUnavailable
    }

    /// ローカル環境スナップショットの永続化契約です。
    private let repository: any DrivingEnvironmentSnapshotRepository
    /// CloudKit 等の遠隔ストア境界です。
    private let remoteStore: any DrivingEnvironmentRemoteStorePort
    /// 気象プロバイダ境界です。
    private let weatherProvider: any DrivingEnvironmentWeatherProviderPort
    /// セッションの位置軌跡読込境界です。
    private let locationTrackPort: any DrivingEnvironmentLocationTrackPort
    /// 自動気象取得設定の読取境界です。
    private let settingsPort: any DrivingEnvironmentSettingsPort
    /// 削除墓石およびアカウント削除状態の確認境界です。
    private let deletionPort: any DrivingEnvironmentSessionDeletionPort
    /// 距離ベース 10 点上限のサンプリングポリシーです。
    private let samplingPolicy: DrivingEnvironmentSamplingPolicy
    /// 取得記録時刻を返す処理です。
    private let now: @Sendable () -> Date

    /// 依存境界を注入してユースケースを生成します。
    ///
    /// 責務: 環境取得・永続化・削除確認・設定確認に必要な各境界を組み立てます。
    /// - Parameters:
    ///   - repository: ローカル GRDB 永続化契約。
    ///   - remoteStore: 遠隔ストア境界。
    ///   - weatherProvider: 気象プロバイダ境界。
    ///   - locationTrackPort: 位置軌跡読込境界。
    ///   - settingsPort: 自動気象取得設定の読取境界。
    ///   - deletionPort: 削除墓石およびアカウント削除状態の確認境界。
    ///   - samplingPolicy: サンプリングポリシー。既定は標準設定。
    ///   - now: 取得時刻生成クロージャ。既定は現在時刻。
    init(
        repository: any DrivingEnvironmentSnapshotRepository,
        remoteStore: any DrivingEnvironmentRemoteStorePort,
        weatherProvider: any DrivingEnvironmentWeatherProviderPort,
        locationTrackPort: any DrivingEnvironmentLocationTrackPort,
        settingsPort: any DrivingEnvironmentSettingsPort,
        deletionPort: any DrivingEnvironmentSessionDeletionPort,
        samplingPolicy: DrivingEnvironmentSamplingPolicy = .init(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.repository = repository
        self.remoteStore = remoteStore
        self.weatherProvider = weatherProvider
        self.locationTrackPort = locationTrackPort
        self.settingsPort = settingsPort
        self.deletionPort = deletionPort
        self.samplingPolicy = samplingPolicy
        self.now = now
    }

    /// 保存済み（GRDB または CloudKit）の環境スナップショットのみを読み込みます（閲覧時専用）。
    ///
    /// 責務: 外部気象プロバイダを一切呼ばずに、削除確認と GRDB → CloudKit の順で既取得データのみを復元します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 保存済みスナップショット、または明示的な利用不能理由。
    func loadSaved(sessionID: ConnectionSessionID, accountIdentifier: String) async -> SessionEnvironmentWeatherResult {
        guard await validateActiveAccount(accountIdentifier) else {
            return .unavailable(.sessionNotFound)
        }
        if Task.isCancelled {
            return .unavailable(.offlineOrFailed)
        }
        do {
            let deletionStatus = try await resolveDeletedSessionStatus(sessionID: sessionID, accountIdentifier: accountIdentifier)
            if deletionStatus == .deleted {
                return .unavailable(.sessionNotFound)
            }
            switch loadLocalSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) {
            case .found(let snapshot):
                return .available(snapshot)
            case .storageUnavailable:
                return .unavailable(.storageUnavailable)
            case .notFound:
                break
            }
            if deletionStatus == .lookupFailed {
                return .unavailable(.offlineOrFailed)
            }
            if let remote = try await restoreRemoteSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) {
                return .available(remote)
            }
            return .unavailable(.notFetchedYet)
        } catch {
            return .unavailable(Self.mapUnavailableReason(error))
        }
    }

    /// 単一セッションの環境データを取得または復元します（既取得優先・未取得時のみ 1 回取得）。
    ///
    /// 責務: アカウント削除・削除墓石・既取得（GRDB/CloudKit）・設定 OFF（任意無視）・位置軌跡を順に検証し、
    /// 未取得かつ条件を満たす場合のみ気象取得を実行して GRDB と CloudKit へ保存します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    ///   - ignoresAutomaticFetchSetting: 手動取得時に自動取得設定 OFF を無視する場合は `true`。既定は `false`。
    /// - Returns: 利用可能な環境スナップショット、または明示的な利用不能理由。
    func execute(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        ignoresAutomaticFetchSetting: Bool = false
    ) async -> SessionEnvironmentWeatherResult {
        guard await validateActiveAccount(accountIdentifier) else {
            return .unavailable(.sessionNotFound)
        }
        if Task.isCancelled {
            return .unavailable(.offlineOrFailed)
        }
        do {
            return try await executeValidated(
                sessionID: sessionID,
                accountIdentifier: accountIdentifier,
                ignoresAutomaticFetchSetting: ignoresAutomaticFetchSetting
            )
        } catch {
            return .unavailable(Self.mapUnavailableReason(error))
        }
    }

    /// アカウント配下の未同期アップロード分および未取得セッション群をバッチ処理します。
    ///
    /// 責務: 削除墓石除外・保留アップロード再送（WeatherKit 再呼出なし）・未取得セッションの順次取得を行い、
    /// 位置不足や設定 OFF は正常スキップ、キャンセルは即再送出し、取得エラーは全件処理後に最初のエラーを投げます。
    /// - Parameters:
    ///   - accountIdentifier: 対象のアカウント識別子。
    ///   - processSession: 未取得セッション 1 件の処理を重複排除ローダー等へ委譲する任意クロージャ。
    /// - Throws: `CancellationError`、削除照会／永続化エラー、または各セッション処理で生じた最初の取得エラー。
    func executePending(
        for accountIdentifier: String,
        processSession: (@Sendable (ConnectionSessionID, String) async throws -> Void)? = nil
    ) async throws {
        guard await validateActiveAccount(accountIdentifier) else {
            return
        }
        try Task.checkCancellation()
        let deletedIDs = try await deletionPort.deletedSessionIDs(for: accountIdentifier)
        try purgeDeletedLocalSnapshots(deletedIDs, accountIdentifier: accountIdentifier)

        var firstError = try await retryPendingRemoteUploads(deletedIDs, accountIdentifier: accountIdentifier)
        guard await settingsPort.isAutomaticWeatherFetchEnabled(for: accountIdentifier) else {
            if let firstError { throw firstError }
            return
        }
        firstError = try await fetchPendingSessions(
            deletedIDs,
            accountIdentifier: accountIdentifier,
            initialError: firstError,
            processSession: processSession
        )
        if let firstError {
            throw firstError
        }
    }

    /// 指定セッションに未完了の遠隔アップロード保留が残っているかを返します。
    ///
    /// 責務: バッチ処理が重複排除タスクへ合流した後に CloudKit 未同期状態を検知できるようにします。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 遠隔アップロード保留中であれば `true`。
    func hasPendingRemoteUpload(sessionID: ConnectionSessionID, accountIdentifier: String) -> Bool {
        ((try? repository.pendingRemoteUploadSessionIDs(for: accountIdentifier)) ?? []).contains(sessionID)
    }

    /// アカウント検証済みセッションに対する単一取得の本体を実行します。
    ///
    /// 責務: 削除墓石・GRDB 既取得・CloudKit 既取得・設定・気象取得と永続化を順に実行します。
    private func executeValidated(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        ignoresAutomaticFetchSetting: Bool
    ) async throws -> SessionEnvironmentWeatherResult {
        let deletionStatus = try await resolveDeletedSessionStatus(sessionID: sessionID, accountIdentifier: accountIdentifier)
        if deletionStatus == .deleted {
            return .unavailable(.sessionNotFound)
        }
        switch loadLocalSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) {
        case .found(let local):
            if deletionStatus == .notDeleted {
                try await syncPendingRemoteIfNeeded(local)
            }
            return .available(local)
        case .storageUnavailable:
            return .unavailable(.storageUnavailable)
        case .notFound:
            break
        }
        if deletionStatus == .lookupFailed {
            return .unavailable(.offlineOrFailed)
        }
        if let remote = try await restoreRemoteSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) {
            return .available(remote)
        }
        if !ignoresAutomaticFetchSetting {
            guard await settingsPort.isAutomaticWeatherFetchEnabled(for: accountIdentifier) else {
                return .unavailable(.disabledBySettings)
            }
        }
        let snapshot = try await fetchFromProviderAndPersist(
            sessionID: sessionID,
            accountIdentifier: accountIdentifier,
            throwOnRemoteFailure: false
        )
        return .available(snapshot)
    }

    /// キャンセル済みまたは削除／失効中アカウントでないことを検証します。
    ///
    /// 責務: 永続化・遠隔送信直前にキャンセルと削除進行を検出し、残留書き込みを確実に遮断します。
    private func ensureActiveNotCancelled(_ accountIdentifier: String) async throws {
        try Task.checkCancellation()
        guard await validateActiveAccount(accountIdentifier) else {
            throw DrivingEnvironmentError.invalidSession
        }
    }

    /// アカウント識別子の有効性と削除・失効中でないことを検証します。
    ///
    /// 責務: 空アカウントおよび削除／失効進行中アカウントでの操作を早期に遮断します。
    private func validateActiveAccount(_ accountIdentifier: String) async -> Bool {
        let trimmed = accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return !(await deletionPort.isAccountDeletionActive(for: accountIdentifier))
    }

    /// 指定セッションが削除墓石に含まれるかを照会し、含まれる場合はローカル残存分も消去します。
    ///
    /// 責務: クラウド削除済みセッションの復活を防ぎ、通信エラー時とキャンセルを切り分けます。
    private func resolveDeletedSessionStatus(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async throws -> DeletedCheckStatus {
        let deletedIDs: Set<ConnectionSessionID>
        do {
            deletedIDs = try await deletionPort.deletedSessionIDs(for: accountIdentifier)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return .lookupFailed
        }
        if deletedIDs.contains(sessionID) {
            try? repository.delete(sessionID: sessionID, accountIdentifier: accountIdentifier)
            return .deleted
        }
        return .notDeleted
    }

    /// ローカル GRDB からスナップショットを読み込み、存在可否と障害を区別して返します。
    ///
    /// 責務: 未保存の `nil` とストレージ利用不能エラーを混同せずに呼び出し元へ伝えます。
    private func loadLocalSnapshot(sessionID: ConnectionSessionID, accountIdentifier: String) -> LocalLookupResult {
        do {
            if let snapshot = try repository.snapshot(for: sessionID, accountIdentifier: accountIdentifier) {
                return .found(snapshot)
            }
            return .notFound
        } catch {
            return .storageUnavailable
        }
    }

    /// ローカル既取得スナップショットがアップロード保留中であれば WeatherKit を呼ばずに CloudKit 再送を試みます。
    ///
    /// 責務: 既存のローカル保存データを損なわず、未同期分のみ遠隔ストアへ補完アップロードします。
    private func syncPendingRemoteIfNeeded(_ snapshot: DrivingEnvironmentSnapshot) async throws {
        try await ensureActiveNotCancelled(snapshot.accountIdentifier)
        let pendingIDs = (try? repository.pendingRemoteUploadSessionIDs(for: snapshot.accountIdentifier)) ?? []
        guard pendingIDs.contains(snapshot.sessionID) else { return }
        do {
            try await uploadAndMarkSynced(snapshot)
        } catch is CancellationError {
            throw CancellationError()
        } catch DrivingEnvironmentError.invalidSession {
            throw DrivingEnvironmentError.invalidSession
        } catch {
            // CloudKit 再送失敗時はローカル保存と pendingRemoteUpload 状態を維持して次回に持ち越す
        }
    }

    /// CloudKit へ既取得レコードがある場合に取得し、ローカル GRDB へ非保留状態でキャッシュします。
    ///
    /// 責務: 別端末で取得済みの気象データを再取得せず復元してローカル永続化します。
    private func restoreRemoteSnapshot(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async throws -> DrivingEnvironmentSnapshot? {
        guard let remote = try await remoteStore.fetch(sessionID: sessionID, accountIdentifier: accountIdentifier) else {
            return nil
        }
        try await ensureActiveNotCancelled(accountIdentifier)
        try repository.save(remote, isPendingRemoteUpload: false)
        return remote
    }

    /// 軌跡読込・距離ベースサンプリング・気象取得を行い、全必須地点成功時のみ GRDB／CloudKit へ保存します。
    ///
    /// 責務: 部分取得や失敗を保存せず原子的にスナップショットを構築・保存します。
    private func fetchFromProviderAndPersist(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        throwOnRemoteFailure: Bool
    ) async throws -> DrivingEnvironmentSnapshot {
        let fixes = try await locationTrackPort.loadTrack(sessionID: sessionID, accountIdentifier: accountIdentifier)
        guard let plan = samplingPolicy.makePlan(from: fixes) else {
            throw DrivingEnvironmentError.insufficientLocationSamples
        }
        try Task.checkCancellation()
        let weatherSamples = try await weatherProvider.fetchWeather(at: plan.points)
        guard weatherSamples.count == plan.points.count,
              let snapshot = DrivingEnvironmentSnapshot(
                  sessionID: sessionID,
                  accountIdentifier: accountIdentifier,
                  fetchedAt: now(),
                  samplingStrategy: plan.strategy,
                  totalDistanceMeters: plan.totalDistanceMeters,
                  samples: weatherSamples
              )
        else {
            throw DrivingEnvironmentError.weatherFetchFailed
        }
        try await ensureActiveNotCancelled(accountIdentifier)
        try repository.save(snapshot, isPendingRemoteUpload: true)
        try await uploadWithCancellationGuard(snapshot, throwOnRemoteFailure: throwOnRemoteFailure)
        return snapshot
    }

    /// CloudKit 保存とアップロード済みマークを実行し、非キャンセル失敗の伝播有無を制御します。
    ///
    /// 責務: `CancellationError` は必ず再送出し、単一取得時はローカル保存を維持して正常返却します。
    private func uploadWithCancellationGuard(
        _ snapshot: DrivingEnvironmentSnapshot,
        throwOnRemoteFailure: Bool
    ) async throws {
        do {
            try await uploadAndMarkSynced(snapshot)
        } catch is CancellationError {
            throw CancellationError()
        } catch DrivingEnvironmentError.invalidSession {
            throw DrivingEnvironmentError.invalidSession
        } catch {
            if throwOnRemoteFailure {
                throw error
            }
        }
    }

    /// 構築済みスナップショットを CloudKit へ保存し、成功時のみローカルの保留状態を解除します。
    ///
    /// 責務: 遠隔保存直前とローカル保留解除直前にキャンセルおよびアカウント有効性を検査し、残留書き込みを防ぎます。
    private func uploadAndMarkSynced(_ snapshot: DrivingEnvironmentSnapshot) async throws {
        try await ensureActiveNotCancelled(snapshot.accountIdentifier)
        try await remoteStore.save(snapshot)
        try await ensureActiveNotCancelled(snapshot.accountIdentifier)
        try repository.markRemoteUploaded(sessionID: snapshot.sessionID, accountIdentifier: snapshot.accountIdentifier)
    }

    /// 削除墓石に含まれるローカルスナップショットを消去します。
    ///
    /// 責務: クラウド上で削除済みのセッションがローカルに残存して再送信されるのを防ぎます。
    private func purgeDeletedLocalSnapshots(
        _ deletedIDs: Set<ConnectionSessionID>,
        accountIdentifier: String
    ) throws {
        for sessionID in deletedIDs {
            try Task.checkCancellation()
            try repository.delete(sessionID: sessionID, accountIdentifier: accountIdentifier)
        }
    }

    /// 保留中の遠隔アップロードを WeatherKit 再呼出なしで再送します。
    ///
    /// 責務: 取得済みスナップショットのクラウド同期を補完し、失敗時は最初の非キャンセルエラーを返します。
    private func retryPendingRemoteUploads(
        _ deletedIDs: Set<ConnectionSessionID>,
        accountIdentifier: String
    ) async throws -> (any Error)? {
        let pendingUploads = try repository.pendingRemoteUploadSessionIDs(for: accountIdentifier)
        var firstError: (any Error)?
        for sessionID in pendingUploads where !deletedIDs.contains(sessionID) {
            try Task.checkCancellation()
            guard await validateActiveAccount(accountIdentifier) else {
                return firstError
            }
            guard let snapshot = try repository.snapshot(for: sessionID, accountIdentifier: accountIdentifier) else {
                continue
            }
            do {
                try await uploadAndMarkSynced(snapshot)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        return firstError
    }

    /// 未取得の終了済みセッション群に対して順次環境データを取得・保存します。
    ///
    /// 責務: 位置不足や設定無効は正常スキップし、その他の失敗は残りセッション続行後に最初のエラーを返します。
    private func fetchPendingSessions(
        _ deletedIDs: Set<ConnectionSessionID>,
        accountIdentifier: String,
        initialError: (any Error)?,
        processSession: (@Sendable (ConnectionSessionID, String) async throws -> Void)?
    ) async throws -> (any Error)? {
        let pendingFetches = try repository.pendingFetchSessionIDs(for: accountIdentifier)
        var firstError = initialError
        for sessionID in pendingFetches where !deletedIDs.contains(sessionID) {
            try Task.checkCancellation()
            guard await validateActiveAccount(accountIdentifier) else {
                return firstError
            }
            do {
                if let processSession {
                    try await processSession(sessionID, accountIdentifier)
                } else {
                    try await processPendingFetchSession(sessionID: sessionID, accountIdentifier: accountIdentifier)
                }
            } catch is CancellationError {
                throw CancellationError()
            } catch DrivingEnvironmentError.insufficientLocationSamples,
                    DrivingEnvironmentError.automaticFetchDisabled {
                continue
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        return firstError
    }

    /// バッチ内の 1 セッションについて CloudKit 復元または気象新規取得を実行します。
    ///
    /// 責務: 既取得のクラウド復元を優先し、未取得時のみプロバイダ取得へ進みます。
    private func processPendingFetchSession(sessionID: ConnectionSessionID, accountIdentifier: String) async throws {
        if try await restoreRemoteSnapshot(sessionID: sessionID, accountIdentifier: accountIdentifier) != nil {
            return
        }
        _ = try await fetchFromProviderAndPersist(sessionID: sessionID, accountIdentifier: accountIdentifier, throwOnRemoteFailure: true)
    }

    /// エラーを `SessionEnvironmentUnavailableReason` へ変換します。
    ///
    /// 責務: ドメインエラーおよび通信・永続化エラーを UI／`Analysis` 向け理由へ統一写像します。
    private static func mapUnavailableReason(_ error: any Error) -> SessionEnvironmentUnavailableReason {
        guard let domainError = error as? DrivingEnvironmentError else {
            return .offlineOrFailed
        }
        switch domainError {
        case .automaticFetchDisabled:
            return .disabledBySettings
        case .insufficientLocationSamples:
            return .noLocationTrack
        case .invalidSession, .integrityConflict:
            return .sessionNotFound
        case .persistenceUnavailable:
            return .storageUnavailable
        case .weatherProviderUnavailable, .weatherFetchFailed, .remoteStoreFailed:
            return .offlineOrFailed
        }
    }
}
