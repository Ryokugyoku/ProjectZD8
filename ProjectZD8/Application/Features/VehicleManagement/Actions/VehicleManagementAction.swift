import Foundation

/// 車両一覧、登録確認、編集からApplicationへ通知する操作です。
enum VehicleManagementAction {
    /// 認証済みアカウントへ車両スコープを切り替えます。
    case accountIdentifierChanged(String?)
    /// HOME接続操作からOBD識別を要求します。
    case identifyRequested(OBDConnectionEndpoint)
    /// 直前と同じOBD終端で識別を再試行します。
    case identificationRetryRequested
    /// 未登録の車両識別結果を受け入れて編集へ進みます。
    case identificationConfirmed
    /// 未登録の車両識別結果を受け入れて、車両を登録せずに接続・記録を始めます。
    case unregisteredConnectionConfirmed
    /// 車両未登録のまま記録したログで観測したVINから新規プロフィール入力を開始します。
    case observedVINRegistrationRequested(String)
    /// 未登録の車両識別子に対する登録導線をキャンセルします。
    case registrationCancelled
    /// 新規または既存プロフィールを保存します。
    case vehicleSaved(VehicleProfile)
    /// 指定車両の編集を開始します。
    case editRequested(VehicleID)
    /// プロフィール編集を終了します。
    case editCancelled
    /// 編集中プロフィールへユーザーが選んだ写真を読み込みます。
    case photoSelected(URL)
    /// 指定車両と車両に紐づく全セッションを削除します。
    case vehicleDeleted(VehicleID)
    /// 同期先から車両一覧を再読込します。
    case refreshRequested
    /// 指定車両の対応PID収集設定を開きます。
    case pidSettingsRequested(VehicleID)
    /// 1件のPID収集選択を変更します。
    case pidCollectionChanged(OBDPIDRequest, Bool)
    /// PID収集設定を閉じます。
    case pidSettingsClosed
    /// 接続セッションが始まった・続行に採用された・終わったことを通知します。
    ///
    /// `isSessionActive` は、通知の時点で現在の接続セッションがあるかどうかです。
    case connectionSessionActivityChanged(isSessionActive: Bool)
}
