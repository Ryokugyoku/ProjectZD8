import ZD8Domain
/// 軌跡記録設定の画面から送られる操作です。
enum RouteRecordingSettingsAction: Equatable {
    /// 記録のオン・オフが切り替えられました。
    case toggled(isEnabled: Bool)
    /// 位置情報の許可状態が変わりました。
    case permissionChanged(LocationPermission)
    /// 端末ローカル保存先から最新の設定を読み直し、表示状態と記録ユースケースへ反映します。
    case reloadPreference
}
