import ZD8Domain
/// 設定画面から通知する「エンジン停止とみなす時間」の操作です。
enum VehicleOffDetectionDelayAction: Equatable, Sendable {
    /// 選択肢が選ばれたことを通知します。
    case delaySelected(VehicleOffDetectionDelay)
    /// 端末ローカル保存先から最新の設定を読み直し、表示状態へ反映します。
    case reloadPreference
}
