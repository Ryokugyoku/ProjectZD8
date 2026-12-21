#if os(iOS)
import Foundation
import ZD8Domain

/// 記録セッション終了後の後処理(`BGProcessingTask`)と終了直後の軌跡アップロードを、iOSのルートの依存関係へ結び付けます。
///
/// 予約は `ConnectionSessionLifecycleModel` の終了保存の通知から、実行はOSの起動ハンドラから行います。
/// アカウント削除や遠隔失効時は停止ゲートを閉じて実行中の後処理・軌跡アップロードをキャンセル・ドレインします。
/// macOSには配線しません。
@MainActor
final class IOSPostSessionProcessingComposition {
    /// 認証状態の確認が終わるのを待つ1回の間隔(ナノ秒)です。
    private static let accountResolutionPollIntervalNanoseconds: UInt64 = 100_000_000
    /// 認証状態の確認が終わるのを待つ回数の上限です(間隔と合わせて約10秒)。
    private static let accountResolutionMaximumPollCount = 100

    /// 予約と起動ハンドラの登録を受け付ける境界です。
    let scheduler: any PostSessionProcessingSchedulerPort
    /// 後処理の実行を予約するユースケースです。
    let schedule: SchedulePostSessionProcessingUseCase
    /// 終了直後に走行ルート(位置の軌跡)のアップロードを1回起動するトリガーです。
    let locationTrackUploadTrigger: ConnectionSessionLocationTrackUploadTrigger
    /// CloudKit 同期・アップロード・削除を直列化する共有コーディネータです。
    let synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator
    /// アカウント別の自動アップロード設定の読み出し元です。
    private let accountSettings: AccountSettingsUseCase
    /// 実行結果・中断を記録する診断境界です。
    private let diagnostics: any PostSessionProcessingDiagnosticsPort
    /// 起動ハンドラを OS スケジューラへ登録する処理です。
    private let registerSchedulerLaunchHandler: (@escaping @MainActor () async -> Bool) -> Void
    /// 実行中の OS 後処理タスクへキャンセルを発行する処理です。
    private let cancelActiveSchedulerTask: @MainActor () -> Void
    /// 実行中の OS 後処理タスクの完了を待つ処理です。
    private let waitForActiveSchedulerTask: @MainActor () async -> Void
    /// アカウント削除ドレイン等により新規受付を停止しているかどうかです。
    private var isSuspended = false

    /// 本番向けの OS スケジューラ・統合ログ・アカウント設定ストアを使って組み立てます。
    ///
    /// 責務: `BGTaskScheduler` 実装と診断・設定ストアを結び付けた本番用の後処理構成を生成します。
    /// - Parameter synchronizationCoordinator: CloudKit 処理を直列化する共有コーディネータ。
    convenience init(
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator()
    ) {
        let scheduler = IOSBackgroundTaskPostSessionProcessingScheduler()
        self.init(
            scheduler: scheduler,
            diagnostics: OSLogPostSessionProcessingDiagnosticsAdapter(),
            accountSettingsStore: UbiquitousKeyValueStoreAccountSettingsStore(),
            locationTrackSyncDiagnostics: OSLogConnectionSessionLocationTrackSyncDiagnosticsAdapter(),
            synchronizationCoordinator: synchronizationCoordinator,
            registerSchedulerLaunchHandler: { scheduler.registerLaunchHandler(run: $0) },
            cancelActiveSchedulerTask: { scheduler.cancelActiveTask() },
            waitForActiveSchedulerTask: { await scheduler.waitUntilActiveTaskFinished() }
        )
    }

    /// 予約境界・診断・設定ストアを注入して組み立てます(単体テスト用 DI 対応)。
    ///
    /// 責務: `BGTaskScheduler` 登録や永続ストアをテストダブルへ差し替えられる形で後処理構成を初期化します。
    /// - Parameters:
    ///   - scheduler: 後処理予約を受け付ける境界。
    ///   - diagnostics: 予約・実行経過を記録する診断境界。
    ///   - accountSettingsStore: 自動アップロード設定の読み出し元。
    ///   - locationTrackSyncDiagnostics: 即時軌跡アップロードの診断境界。
    ///   - synchronizationCoordinator: CloudKit 処理を直列化する共有コーディネータ。
    ///   - registerSchedulerLaunchHandler: 起動ハンドラの登録処理。
    ///   - cancelActiveSchedulerTask: 実行中 OS タスクへのキャンセル処理。
    ///   - waitForActiveSchedulerTask: 実行中 OS タスクの完了待機処理。
    init(
        scheduler: any PostSessionProcessingSchedulerPort,
        diagnostics: any PostSessionProcessingDiagnosticsPort,
        accountSettingsStore: any AccountSettingsStorePort,
        locationTrackSyncDiagnostics: any ConnectionSessionLocationTrackSyncDiagnosticsPort,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator = LogHistoryCloudSynchronizationCoordinator(),
        registerSchedulerLaunchHandler: @escaping (@escaping @MainActor () async -> Bool) -> Void = { _ in },
        cancelActiveSchedulerTask: @escaping @MainActor () -> Void = {},
        waitForActiveSchedulerTask: @escaping @MainActor () async -> Void = {}
    ) {
        self.scheduler = scheduler
        self.diagnostics = diagnostics
        self.synchronizationCoordinator = synchronizationCoordinator
        self.registerSchedulerLaunchHandler = registerSchedulerLaunchHandler
        self.cancelActiveSchedulerTask = cancelActiveSchedulerTask
        self.waitForActiveSchedulerTask = waitForActiveSchedulerTask
        schedule = SchedulePostSessionProcessingUseCase(
            scheduler: scheduler,
            diagnostics: diagnostics
        )
        accountSettings = AccountSettingsUseCase(store: accountSettingsStore)
        locationTrackUploadTrigger = ConnectionSessionLocationTrackUploadTrigger(
            diagnostics: locationTrackSyncDiagnostics
        )
    }

    /// 終了を保存できたセッションの所有アカウントの自動アップロード設定と自動気象取得設定で、後処理を予約し、軌跡の即時送信を起動します。
    ///
    /// 責務: 停止ゲートが開いている場合のみ、1件の終了保存の通知を予約要求と軌跡の即時送信の要求へ変換します。
    /// - Parameter session: 終了を保存できたセッション。
    func sessionEndPersisted(_ session: ConnectionSession) {
        guard !isSuspended else { return }
        let automaticUploadEnabled = isAutomaticUploadEnabled(for: session.accountIdentifier)
        let automaticWeatherFetchEnabled = isAutomaticWeatherFetchEnabled(for: session.accountIdentifier)
        schedule.execute(
            automaticUploadEnabled: automaticUploadEnabled,
            automaticWeatherFetchEnabled: automaticWeatherFetchEnabled
        )
        locationTrackUploadTrigger.sessionDidEnd(session, automaticUploadEnabled: automaticUploadEnabled)
    }

    /// アカウント削除・遠隔失効の開始時に同期的に停止ゲートを閉じ、予約取消と実行中タスクのキャンセルを発行します。
    ///
    /// 責務: 取得停止待機中のすり抜けを防ぐため、`BGTask` 予約・実行中タスク・即時軌跡送信・共有コーディネータを即時停止します。
    func beginAccountDeletionDrain() {
        isSuspended = true
        schedule.suspendAndCancelScheduled()
        cancelActiveSchedulerTask()
        locationTrackUploadTrigger.beginSuspension()
        synchronizationCoordinator.beginSuspension()
    }

    /// アカウント削除前に実行中の即時軌跡送信・バックグラウンド後処理タスク・共有コーディネータの完了まで待ちます。
    ///
    /// 責務: すべての後処理とバックグラウンド転送が完全にアイドルになるまで待機します。
    func waitUntilDrainedForAccountDeletion() async {
        beginAccountDeletionDrain()
        await locationTrackUploadTrigger.suspendAndWaitUntilIdle()
        await waitForActiveSchedulerTask()
        await synchronizationCoordinator.suspendAndDrain()
    }

    /// アカウント削除の失敗復帰または再サインイン時に停止ゲートを解除して後処理を再開します。
    ///
    /// 責務: 予約・即時軌跡送信・共有コーディネータのゲートを再び開きます。
    func resumeAfterAccountDeletion() {
        isSuspended = false
        schedule.resume()
        locationTrackUploadTrigger.resume()
        synchronizationCoordinator.resume()
    }

    /// 後処理の起動ハンドラを登録します。アプリの起動完了より前に1回だけ呼びます。
    ///
    /// 責務: 共有コーディネータで直列化した同期・軌跡アップロード・整理の各ステップを `BGTaskScheduler` の起動ハンドラへ結び付けます。
    /// - Parameters:
    ///   - foundation: 接続セッション保存先と履歴モデルを持つ共通の土台。
    ///   - liveTelemetry: 記録中かどうかを持つPID継続取得のモデル。
    ///   - authentication: サインイン中アカウントの持ち主。
    func registerLaunchHandler(
        foundation: ApplicationRootFoundation,
        liveTelemetry: LiveTelemetryModel,
        authentication: AuthenticationSessionModel
    ) {
        let storage = foundation.storage.sessions
        let synchronization = IOSApplicationComposition.makeConnectionSessionSynchronization(storage: storage)
        let eviction = EvictStaleConnectionSessionRawLogsUseCase(sessionRepository: storage, rawLogRepository: storage)
        let history = foundation.history
        let locationTrackUpload = ConnectionSessionLocationTrackSyncComposition.makeUploadUseCase(database: foundation.database)
        let fallbackFetchEnvironment = DrivingEnvironmentComposition.makeFetchUseCase(
            database: foundation.database,
            synchronizationCoordinator: synchronizationCoordinator,
            isAccountDeletionActive: { [weak self, weak authentication] accountIdentifier in
                let isLocalDeletionActive = await MainActor.run {
                    if self?.isSuspended == true { return true }
                    guard let phase = authentication?.state.phase else { return false }
                    return phase == .deletingAccount || phase == .revokingSession
                }
                if isLocalDeletionActive { return true }
                return await DrivingEnvironmentComposition.isRemoteAccountDeleted(accountIdentifier)
            }
        )
        let environmentLoader = foundation.sessionEnvironmentWeather as? LoadSessionDrivingEnvironmentUseCase
        let run = makeRunUseCase(
            isRecordingActive: { liveTelemetry.state.isConnectionActive },
            resolveAccountIdentifier: { await Self.resolveAccountIdentifier(authentication) },
            upload: { accountIdentifier in
                try await synchronization.execute(accountIdentifier: accountIdentifier, uploadsPendingSessions: true)
                history.send(.localDataChanged)
            },
            uploadLocationTracks: { accountIdentifier in
                try await locationTrackUpload.execute(accountIdentifier: accountIdentifier)
            },
            evictStaleRawLogs: { accountIdentifier in
                try eviction.execute(accountIdentifier: accountIdentifier)
                history.send(.localDataChanged)
            },
            isAutomaticWeatherFetchEnabled: { [weak self] accountIdentifier in
                self?.isAutomaticWeatherFetchEnabled(for: accountIdentifier) ?? false
            },
            fetchDrivingEnvironment: { [weak self, weak authentication] accountIdentifier in
                let isLocalDeletionActive = await MainActor.run {
                    if self?.isSuspended == true { return true }
                    guard let phase = authentication?.state.phase else { return false }
                    return phase == .deletingAccount || phase == .revokingSession
                }
                if isLocalDeletionActive {
                    throw CancellationError()
                }
                if let environmentLoader {
                    try await environmentLoader.fetchPendingBatch(for: accountIdentifier)
                } else {
                    try await fallbackFetchEnvironment.executePending(for: accountIdentifier)
                }
            }
        )
        registerSchedulerLaunchHandler { await run.execute() == .completed }
    }

    /// 即時軌跡送信の接続と共有コーディネータによる直列化を組み込んだ後処理実行ユースケースを生成します。
    ///
    /// 責務: `BGTaskScheduler` 登録を切り離した形で、テスト可能な `RunPostSessionProcessingUseCase` と即時送信トリガーを配線します。
    /// - Parameters:
    ///   - isRecordingActive: 記録中かどうかを返す処理。
    ///   - resolveAccountIdentifier: サインイン中アカウントの識別子を返す処理。
    ///   - upload: 送信待ちを含むセッション同期処理。
    ///   - uploadLocationTracks: 未送信の走行ルートをアップロードする処理。
    ///   - evictStaleRawLogs: 保持期限切れの Raw キャッシュを整理する処理。
    ///   - isAutomaticWeatherFetchEnabled: 指定アカウントの自動気象取得設定を返す処理。省略時は保存先を参照します。
    ///   - fetchDrivingEnvironment: 未取得走行環境データを取得する処理。省略時は何もしません。
    /// - Returns: 各ステップが共有コーディネータで直列化された後処理ユースケース。
    func makeRunUseCase(
        isRecordingActive: @escaping @MainActor () -> Bool,
        resolveAccountIdentifier: @escaping @MainActor () async -> String?,
        upload: @escaping @MainActor (String) async throws -> Void,
        uploadLocationTracks: @escaping @MainActor (String) async throws -> ConnectionSessionLocationTrackUploadReport,
        evictStaleRawLogs: @escaping @MainActor (String) async throws -> Void,
        isAutomaticWeatherFetchEnabled: (@MainActor (String) -> Bool)? = nil,
        fetchDrivingEnvironment: @escaping @MainActor (String) async throws -> Void = { _ in }
    ) -> RunPostSessionProcessingUseCase {
        let coordinator = synchronizationCoordinator
        locationTrackUploadTrigger.connect { accountIdentifier in
            try await coordinator.perform {
                try await uploadLocationTracks(accountIdentifier)
            }
        }
        return RunPostSessionProcessingUseCase(
            isRecordingActive: isRecordingActive,
            resolveAccountIdentifier: resolveAccountIdentifier,
            isAutomaticUploadEnabled: { [weak self] in self?.isAutomaticUploadEnabled(for: $0) ?? false },
            upload: { accountIdentifier in
                try await coordinator.perform {
                    try await upload(accountIdentifier)
                }
            },
            uploadLocationTracks: { accountIdentifier in
                try await coordinator.perform {
                    _ = try await uploadLocationTracks(accountIdentifier)
                }
            },
            evictStaleRawLogs: { accountIdentifier in
                try await coordinator.perform {
                    try await evictStaleRawLogs(accountIdentifier)
                }
            },
            schedule: schedule,
            diagnostics: diagnostics,
            isAutomaticWeatherFetchEnabled: isAutomaticWeatherFetchEnabled ?? { [weak self] in
                self?.isAutomaticWeatherFetchEnabled(for: $0) ?? false
            },
            fetchDrivingEnvironment: { accountIdentifier in
                try await coordinator.perform {
                    try await fetchDrivingEnvironment(accountIdentifier)
                }
            }
        )
    }

    /// 指定アカウントの自動アップロード設定を保存先から読みます。
    ///
    /// 責務: アカウント識別子を保存済みの自動アップロード設定(未保存なら既定のオフ)へ変換します。
    /// - Parameter accountIdentifier: 設定を読むアカウントの識別子。
    /// - Returns: 自動アップロードがオンなら `true`。
    private func isAutomaticUploadEnabled(for accountIdentifier: String) -> Bool {
        accountSettings.load(for: accountIdentifier).automaticSessionUploadEnabled
    }

    /// 指定アカウントの自動気象取得設定を保存先から読みます。
    ///
    /// 責務: アカウント識別子を保存済みの自動気象取得設定(未保存なら既定のオン)へ変換します。
    /// - Parameter accountIdentifier: 設定を読むアカウントの識別子。
    /// - Returns: 自動気象取得がオンなら `true`。
    private func isAutomaticWeatherFetchEnabled(for accountIdentifier: String) -> Bool {
        accountSettings.load(for: accountIdentifier).automaticWeatherFetchEnabled
    }

    /// サインイン中アカウントの識別子を、保存済みセッションの確認が終わるまで上限付きで待って返します。
    ///
    /// 責務: バックグラウンド起動直後の確認中(`.checkingSession` / `.signingIn`)を待ち、サインイン済みの時だけ識別子を返します。
    /// `.signedOut`・`.deletingAccount`・`.revokingSession` では即時に `nil` を返し、確認中が待機上限に達した場合も `nil` を返します
    /// (いずれも `.deferredForUnavailableAccount` となり無限再予約ループを防ぐため再予約せず、次のセッション終了等で再開します)。
    /// - Parameter authentication: 認証状態の持ち主。
    /// - Returns: サインイン済みアカウントの識別子。未サインイン・削除中・上限到達・キャンセルでは `nil`。
    private static func resolveAccountIdentifier(_ authentication: AuthenticationSessionModel) async -> String? {
        for _ in 0..<accountResolutionMaximumPollCount {
            switch authentication.state.phase {
            case .signedIn: return authentication.state.session?.userIdentifier
            case .signedOut, .deletingAccount, .revokingSession: return nil
            case .checkingSession, .signingIn: break
            }
            do {
                try await Task.sleep(nanoseconds: accountResolutionPollIntervalNanoseconds)
            } catch {
                return nil
            }
        }
        return nil
    }
}
#endif
