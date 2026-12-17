/// 常時表示の開始が失敗した原因の分類です。
///
/// 許可不足は設定変更を伴うため前面復帰時のみ再確認し、一時的・バックグラウンド制約による失敗は自動再試行の対象にします。
nonisolated enum RecordingSessionActivityStartFailureKind: Equatable, Sendable {
    /// 端末またはユーザー設定で Live Activity が許可されていません。
    case notAuthorized
    /// バックグラウンド遷移競合やシステム制約などの一時的な失敗です。
    case transientOrBackgroundBlocked

    /// 開始境界のエラーから失敗種別を判定します。
    ///
    /// 責務: `SessionActivityPortError.notAuthorized` を恒久的許可不足、それ以外を一時的失敗へ分類します。
    /// - Parameter error: 常時表示境界が送出したエラー。
    init(error: any Error) {
        if let portError = error as? SessionActivityPortError, portError == .notAuthorized {
            self = .notAuthorized
        } else {
            self = .transientOrBackgroundBlocked
        }
    }
}
