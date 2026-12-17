/// 記録中の常時表示の[切断]操作を、手動切断と同じ取得停止の要求へ変換します。
///
/// 記録中でなければ何もしません(停止済み・停止処理中・未開始のいずれでも成功扱いで終わります)。
@MainActor
final class StopRecordingFromSessionActivityUseCase {
    /// 取得停止を受け付けられる状態かどうかを返す判定処理です。
    private let canStopRecording: @MainActor () -> Bool
    /// 手動切断と同じ経路で取得停止を要求する処理です。
    private let requestStop: @MainActor () -> Void
    /// 停止要求を受け付けたか断ったかを残す診断記録です。未設定なら記録しません。
    private let lifecycleDiagnostics: (any RecordingSessionActivityLifecycleDiagnosticsPort)?

    /// 停止可否の判定と停止要求先を固定して生成します。
    ///
    /// 責務: 停止の判定に使う狭い真偽クロージャと停止の送り先を注入で受け取ります。
    /// - Parameters:
    ///   - canStopRecording: 記録中(停止処理中を除く)で停止を要求できるかどうかを返す処理。
    ///   - requestStop: 手動切断と同じ経路で停止を要求する処理。
    ///   - lifecycleDiagnostics: 停止要求を受け付けたか断ったかを残す診断記録。
    init(
        canStopRecording: @escaping @MainActor () -> Bool,
        requestStop: @escaping @MainActor () -> Void,
        lifecycleDiagnostics: (any RecordingSessionActivityLifecycleDiagnosticsPort)? = nil
    ) {
        self.canStopRecording = canStopRecording
        self.requestStop = requestStop
        self.lifecycleDiagnostics = lifecycleDiagnostics
    }

    /// [切断]操作を実行します。
    ///
    /// 責務: 記録中(停止処理中を除く)の時だけ停止を要求し、受け付けたか断ったかを診断へ残します。
    /// - Returns: 停止を要求したなら `true`、記録中でなく何もしなかったなら `false`。
    @discardableResult
    func execute() -> Bool {
        guard canStopRecording() else {
            lifecycleDiagnostics?.stopRequestDeclined()
            return false
        }
        requestStop()
        lifecycleDiagnostics?.stopRequestAccepted()
        return true
    }
}
