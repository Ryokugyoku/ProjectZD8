/// 自動記録設定と記録開始方法の選択画面から通知する操作です。
enum AutomaticRecordingPreferenceAction: Equatable, Sendable {
    /// サインイン状態の変化を通知します。
    case signInStateChanged(isSignedIn: Bool)
    /// 非デモのプライマリーアダプター設定有無の変化を通知します。
    case primaryAdapterAvailabilityChanged(hasPrimaryAdapter: Bool)
    /// 設定画面で選択肢が選ばれたことを通知します。
    case settingsChoiceSelected(AutomaticRecordingChoice)
    /// 初回の選択画面で選択肢が選ばれたことを通知します。
    case promptChoiceSelected(AutomaticRecordingChoice)
    /// 端末ローカル保存先から最新の設定・表示済みフラグ・プライマリーアダプター設定有無を読み直し、表示状態へ反映します。
    case reloadPreference
}
