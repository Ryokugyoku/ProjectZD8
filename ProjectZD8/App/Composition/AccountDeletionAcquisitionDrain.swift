import Foundation
import ZD8Domain

/// アカウント削除の開始時に、自動アップロードを止め、PID継続取得の終了を上限付きで待つ配線です。
///
/// 取得の終了通知(`LiveTelemetryModel` の停止完了。接続セッションの保存はその完了時に同期で行われる)を、
/// 取得段階が接続中でなくなることで確認します。
@MainActor
final class AccountDeletionAcquisitionDrain: AccountDeletionAcquisitionDrainPort {
    /// 待ちの上限回数の既定値です。
    static let defaultMaximumPollCount = 300

    /// 待ちの間隔の既定値です。
    static let defaultPollInterval: Duration = .milliseconds(100)

    /// 終了を指示し、状態を確認するPID継続取得のモデルです。
    private let liveTelemetry: LiveTelemetryModel

    /// 終了で保存されるセッションが自動アップロードされないよう、アップロードを止める処理です。
    private let suspendAutomaticUpload: @MainActor () -> Void

    /// 終了保存待ちの後に、進行中の CloudKit/バックグラウンド転送と後処理の終了を待つ処理です。
    private let drainBackgroundTransfers: @MainActor () async -> Void

    /// 削除失敗で認証済みへ戻る際に、停止していたバックグラウンド転送と自動アップロード設定を再開する処理です。
    private let resumeBackgroundTransfers: @MainActor () -> Void

    /// 待ちの上限回数です。
    private let maximumPollCount: Int

    /// 確認の間隔です。
    private let pollInterval: Duration

    /// 待機に使う処理です。テストは実時間を待たない実装を渡します。
    private let sleep: @Sendable (Duration) async throws -> Void

    /// 終了を待つ対象と上限を固定します。
    ///
    /// 責務: 取得モデルと自動アップロード停止・転送ドレイン・失敗復帰再開・待ちの上限を結び付けます。
    /// - Parameters:
    ///   - liveTelemetry: 終了を指示するPID継続取得のモデル。
    ///   - suspendAutomaticUpload: 自動アップロードと後処理ゲートを同期停止する処理。
    ///   - drainBackgroundTransfers: 進行中のバックグラウンド転送・後処理が完全に止まるまで待つ処理。
    ///   - resumeBackgroundTransfers: 削除失敗復帰時に停止ゲートと設定を再開する処理。
    ///   - maximumPollCount: 待ちの上限回数。
    ///   - pollInterval: 確認の間隔。
    ///   - sleep: 待機に使う処理。
    init(
        liveTelemetry: LiveTelemetryModel,
        suspendAutomaticUpload: @escaping @MainActor () -> Void,
        drainBackgroundTransfers: @escaping @MainActor () async -> Void = {},
        resumeBackgroundTransfers: @escaping @MainActor () -> Void = {},
        maximumPollCount: Int = AccountDeletionAcquisitionDrain.defaultMaximumPollCount,
        pollInterval: Duration = AccountDeletionAcquisitionDrain.defaultPollInterval,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.liveTelemetry = liveTelemetry
        self.suspendAutomaticUpload = suspendAutomaticUpload
        self.drainBackgroundTransfers = drainBackgroundTransfers
        self.resumeBackgroundTransfers = resumeBackgroundTransfers
        self.maximumPollCount = maximumPollCount
        self.pollInterval = pollInterval
        self.sleep = sleep
    }

    /// 自動アップロードと後処理ゲートを閉じ、取得とバックグラウンド転送が完全に止まるまで待ちます。
    ///
    /// 責務: 削除でクラウドへ再アップロードされないようにしてから、記録中の取得を `accountSignedOut` で終え、
    /// 進行中の CloudKit/バックグラウンド転送の完了を確認してから戻ります。
    /// - Throws: 上限までに終了を確認できない場合は `AccountDeletionAcquisitionDrainError.timedOut`。キャンセルされた場合は `CancellationError`。
    func endAcquisitionAndWaitUntilSaved() async throws {
        suspendAutomaticUpload()
        liveTelemetry.send(.endRequested(.accountSignedOut))
        try await waitUntilConnectionInactive()
        await drainBackgroundTransfers()
        try Task.checkCancellation()
    }

    /// アカウント削除が失敗または中断した際に、停止していたバックグラウンド転送・後処理・自動アップロード設定を再開します。
    ///
    /// 責務: 削除失敗後に認証済みへ戻った際、後処理や自動送信が恒久停止したままになるのを防ぎます。
    func resumeAfterDeletionFailure() {
        resumeBackgroundTransfers()
    }

    /// 取得モデルが接続中でなくなるまで上限付きで待機します。
    ///
    /// 責務: ポーリング回数上限に達した場合は `.timedOut` を投げます。
    private func waitUntilConnectionInactive() async throws {
        for _ in 0..<maximumPollCount {
            if !liveTelemetry.state.isConnectionActive { return }
            try await sleep(pollInterval)
        }
        if !liveTelemetry.state.isConnectionActive { return }
        throw AccountDeletionAcquisitionDrainError.timedOut
    }
}

extension ApplicationRootModels {
    /// アカウント削除の開始時に取得とバックグラウンド転送を終わらせる待ちを、認証モデルへ結び付けます。
    ///
    /// 責務: 認証モデルへ取得終了・転送ドレイン・失敗再開の境界を渡し、開始時に同期ゲートと自動アップロードを止め、
    /// 削除失敗復帰時には共有コーディネータ・プラットフォーム後処理・設定値を復元します。
    func connectAccountDeletionDrain() {
        let lifecycle = connectionSessionLifecycle
        let history = connectionHistory
        let settings = accountSettings
        let coordinator = logHistorySynchronizationCoordinator
        let beginPlatformDrain = beginPlatformBackgroundTransferDrain
        let waitForPlatformDrain = waitForPlatformBackgroundTransferDrain
        let resumePlatformTransfers = resumePlatformBackgroundTransfers
        let cancelDrivingEnvironment = cancelDrivingEnvironmentWork
        let cancelAnalysisWorkspace = cancelAnalysisWorkspaceWork
        let waitForAnalysisWorkspace = waitForAnalysisWorkspaceDrain
        authentication.acquisitionDrain = AccountDeletionAcquisitionDrain(
            liveTelemetry: liveTelemetry,
            suspendAutomaticUpload: {
                lifecycle.send(.automaticUploadChanged(false))
                history.send(.automaticUploadChanged(false))
                cancelAnalysisWorkspace()
                coordinator.beginSuspension()
                beginPlatformDrain()
            },
            drainBackgroundTransfers: {
                await cancelDrivingEnvironment()
                await waitForAnalysisWorkspace()
                await waitForPlatformDrain()
                await coordinator.suspendAndDrain()
            },
            resumeBackgroundTransfers: {
                coordinator.resume()
                resumePlatformTransfers()
                let automaticUpload = settings.settings.automaticSessionUploadEnabled
                lifecycle.send(.automaticUploadChanged(automaticUpload))
                history.send(.automaticUploadChanged(automaticUpload))
            }
        )
    }
}
