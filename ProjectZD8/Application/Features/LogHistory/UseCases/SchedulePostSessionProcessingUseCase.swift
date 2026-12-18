import Foundation

/// 記録セッション終了後の後処理(アップロードとRawキャッシュの整理)の実行をOSへ予約します。
@MainActor
final class SchedulePostSessionProcessingUseCase {
    /// 実行をOSへ予約する境界です。
    private let scheduler: any PostSessionProcessingSchedulerPort
    /// 予約の成否を残す診断記録の境界です。
    private let diagnostics: any PostSessionProcessingDiagnosticsPort
    /// アカウント削除ドレイン等により予約を停止しているかどうかです。
    private var isSuspended = false

    /// 予約の境界と診断記録の境界を固定して生成します。
    ///
    /// 責務: 予約要求をOSの予約境界と診断記録へ結び付けます。
    /// - Parameters:
    ///   - scheduler: 実行をOSへ予約する境界。
    ///   - diagnostics: 予約の成否を残す診断記録の境界。
    init(
        scheduler: any PostSessionProcessingSchedulerPort,
        diagnostics: any PostSessionProcessingDiagnosticsPort
    ) {
        self.scheduler = scheduler
        self.diagnostics = diagnostics
    }

    /// 新規の後処理予約を停止し、OS へ渡していた予約済み要求を取り消します。
    ///
    /// 責務: アカウント削除や遠隔失効の開始時に後処理の予約を閉じ、既存の予約を破棄して診断記録へ残します。
    func suspendAndCancelScheduled() {
        isSuspended = true
        scheduler.cancelScheduled()
        diagnostics.cancelledScheduled()
    }

    /// 停止していた後処理予約の受付を再開します。
    ///
    /// 責務: 削除失敗からの復帰や再サインイン時に予約ゲートを開きます。
    func resume() {
        isSuspended = false
    }

    /// 後処理の実行を予約します。自動アップロードまたは自動気象取得のいずれかがオンのときネットワーク接続を実行条件にします。
    ///
    /// 責務: 停止中でないことを確認した上で自動アップロード設定と自動気象取得設定を予約条件へ変換して予約し、成否を診断記録と呼び出し元へ返します。
    /// - Parameters:
    ///   - automaticUploadEnabled: アカウントの自動アップロード設定がオンなら `true`。
    ///   - automaticWeatherFetchEnabled: アカウントの自動気象取得設定がオンなら `true`。既定は `false`。
    /// - Returns: 予約できた場合は `true`。停止中またはOSが受け付けなかった場合は `false`。
    @discardableResult
    func execute(automaticUploadEnabled: Bool, automaticWeatherFetchEnabled: Bool = false) -> Bool {
        guard !isSuspended else { return false }
        do {
            try scheduler.schedule(
                requiresNetworkConnectivity: automaticUploadEnabled || automaticWeatherFetchEnabled
            )
            diagnostics.scheduled()
            return true
        } catch {
            let nsError = error as NSError
            diagnostics.scheduleFailed(errorDomain: nsError.domain, errorCode: nsError.code)
            return false
        }
    }
}
