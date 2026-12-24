/// アカウント設定モデルへ通知するスコープおよび選択操作です。
enum AccountSettingsAction: Equatable {
    /// 現在認証済みのアプリ固有Appleユーザー識別子を通知します。
    case accountIdentifierChanged(String?)

    /// 表示言語の選択変更を通知します。
    case languageSelected(SettingsLanguage)

    /// 外観モードの選択変更を通知します。
    case appearanceSelected(SettingsAppearance)

    /// セッション終了時のiCloud自動送信設定変更を通知します。
    case automaticSessionUploadChanged(Bool)

    /// 走行終了後の気象データ自動取得設定変更を通知します。
    case automaticWeatherFetchChanged(Bool)

    /// 未校正（実験的）PIDの表示設定変更を通知します。
    case showsExperimentalPIDsChanged(Bool)

    /// 前面復帰などに伴うアカウント設定の再読込要求を通知します。
    case refreshRequested
}
