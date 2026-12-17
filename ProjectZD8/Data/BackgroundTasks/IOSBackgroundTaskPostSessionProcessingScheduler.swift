#if os(iOS)
import BackgroundTasks
import Foundation
import OSLog

/// 記録セッション終了後の後処理を、`BGTaskScheduler` の `BGProcessingTask` として予約・起動するiOS実装です。
///
/// 実行の判断(記録中・アカウント・設定・順序・結果・再予約)は `RunPostSessionProcessingUseCase` に置き、
/// この型はOSへの予約・起動ハンドラの登録・期限切れの伝達・完了の報告だけを行います(`BGTask` は単体テストで生成できないため)。
/// タスク識別子は `<bundle ID>.post-session-processing` で、Info.plist の `BGTaskSchedulerPermittedIdentifiers` に同じ値が必要です。
///
/// - Important: バックグラウンドでの後処理の起動(OSによる `BGProcessingTask` の実行・期限切れ・完了報告)は実機で未検証です。
///   ビルドが通ることだけを確認しています。
@MainActor
final class IOSBackgroundTaskPostSessionProcessingScheduler: PostSessionProcessingSchedulerPort {
    /// 後処理のタスク識別子です。`Bundle.main.bundleIdentifier` から組み立てます。
    static var taskIdentifier: String {
        "\(Bundle.main.bundleIdentifier ?? "ProjectZD8").post-session-processing"
    }

    /// 起動ハンドラをこのプロセスで登録済みかどうかです。`BGTaskScheduler` へ同じ識別子を2回登録しないために使います。
    private static var hasRegisteredLaunchHandler = false

    /// 予約と登録を受け付けるシステム境界です。
    private let scheduler: BGTaskScheduler

    /// 起動ハンドラの登録失敗を記録するロガーです。
    private let logger = Logger(subsystem: DiagnosticsLogSubsystem.identifier, category: "PostSessionProcessing")

    /// 現在 OS から起動されて実行中の後処理タスクです。
    private var activeWorkTask: Task<Void, Never>?

    /// 実行中の後処理タスク完了を安全に識別するための世代番号です。
    private var activeWorkGeneration: UInt = 0

    /// システム境界を固定して生成します。
    ///
    /// 責務: 予約と登録の送り先を受け取ります。
    /// - Parameter scheduler: 予約と登録を受け付けるシステム境界。
    init(scheduler: BGTaskScheduler = .shared) {
        self.scheduler = scheduler
    }

    /// 破棄時に実行中のタスクがあればキャンセルします。
    isolated deinit {
        activeWorkTask?.cancel()
    }

    /// 後処理を `BGProcessingTaskRequest` として予約します。同じ識別子の予約済み要求は置き換わります。
    ///
    /// 責務: ネットワーク条件を引数のとおり、外部電源を不要として1件の要求をOSへ渡します。
    /// - Parameter requiresNetworkConnectivity: ネットワーク接続を実行条件にする場合は `true`。
    /// - Throws: OSが予約を受け付けなかった場合の `BGTaskScheduler.Error` 等。
    func schedule(requiresNetworkConnectivity: Bool) throws {
        let request = BGProcessingTaskRequest(identifier: Self.taskIdentifier)
        request.requiresNetworkConnectivity = requiresNetworkConnectivity
        request.requiresExternalPower = false
        try scheduler.submit(request)
    }

    /// 予約済みの後処理実行要求を OS のスケジューラから取り消します。
    ///
    /// 責務: 同一タスク識別子の待機中 `BGProcessingTaskRequest` を破棄します。
    func cancelScheduled() {
        scheduler.cancel(taskRequestWithIdentifier: Self.taskIdentifier)
    }

    /// 現在実行中の後処理タスクへキャンセルを発行します。
    ///
    /// 責務: アカウント削除や遠隔失効ドレイン時に、実行中のバックグラウンド後処理を即座に中断します。
    func cancelActiveTask() {
        activeWorkTask?.cancel()
    }

    /// 現在実行中の後処理タスクが終了するまで待ちます。
    ///
    /// 責務: ドレイン時に `RunPostSessionProcessingUseCase` の実行中タスクが残存しない状態を保証します。
    func waitUntilActiveTaskFinished() async {
        while let task = activeWorkTask {
            await task.value
        }
    }

    /// 後処理の起動ハンドラを登録します。アプリの起動完了より前に1回だけ呼びます(2回目以降は何もしません)。
    ///
    /// 責務: OSが後処理を起動したとき `run` を `Task` で走らせ、期限切れでその `Task` をキャンセルし、
    /// `run` が `true`(completed)を返したときだけ成功として完了を報告するハンドラを登録します。
    /// - Parameter run: 後処理を1回実行し、completed なら `true` を返す処理(`RunPostSessionProcessingUseCase` へ結び付けます)。
    /// - Side Effects: 識別子が Info.plist で許可されていない等で登録できなかった場合は fault を出力します。
    func registerLaunchHandler(run: @escaping @MainActor () async -> Bool) {
        guard !Self.hasRegisteredLaunchHandler else { return }
        Self.hasRegisteredLaunchHandler = true
        let registered = scheduler.register(forTaskWithIdentifier: Self.taskIdentifier, using: .main) { [weak self] task in
            MainActor.assumeIsolated {
                guard let self else {
                    task.setTaskCompleted(success: false)
                    return
                }
                self.handle(task, run: run)
            }
        }
        if !registered {
            logger.fault("Post-session processing launch handler registration failed")
        }
    }

    /// OSが起動した1件のタスクを処理します。
    ///
    /// 責務: 実行の `Task` を始め、期限切れと外部停止要求をキャンセルへ、実行結果を完了報告へ写します。
    /// - Parameters:
    ///   - task: OSが起動したタスク。
    ///   - run: 後処理を1回実行し、completed なら `true` を返す処理。
    private func handle(_ task: BGTask, run: @escaping @MainActor () async -> Bool) {
        activeWorkTask?.cancel()
        activeWorkGeneration &+= 1
        let generation = activeWorkGeneration
        let work = Task { @MainActor [weak self] in
            let completed = await run()
            if let self, self.activeWorkGeneration == generation {
                self.activeWorkTask = nil
            }
            task.setTaskCompleted(success: completed)
        }
        activeWorkTask = work
        task.expirationHandler = {
            work.cancel()
        }
    }
}
#endif
