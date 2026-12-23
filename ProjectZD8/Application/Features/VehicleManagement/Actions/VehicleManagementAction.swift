import Foundation
import ZD8Domain

/// 車両一覧、登録確認、編集から Application へ通知する操作です。
enum VehicleManagementAction {
    /// 認証済みアカウントへ車両スコープを切り替えます。
    case accountIdentifierChanged(String?)
    /// HOME 接続操作から OBD 識別を要求します。
    case identifyRequested(OBDConnectionEndpoint)
    /// 直前と同じ OBD 終端で識別を再試行します。
    case identificationRetryRequested
    /// 未登録の車両識別結果を受け入れて編集へ進みます。
    case identificationConfirmed
    /// 未登録の車両識別結果を未紐づけの既存車両へ紐づけて接続へ進みます。
    case linkPendingIdentificationToExistingVehicle(VehicleID)
    /// 未登録の車両識別結果を受け入れて、車両を登録せずに接続・記録を始めます。
    case unregisteredConnectionConfirmed
    /// 車両未登録のまま記録したログで観測した VIN から新規プロフィール入力を開始します。
    case observedVINRegistrationRequested(String)
    /// Garage 一覧の追加ボタンから手動で新規プロフィール入力を開始します。
    case manualRegistrationRequested
    /// 未登録車両として接続中に、現在接続中の識別情報を引き継いで途中登録入力を開始します。
    case unregisteredConnectionRegistrationRequested
    /// 未登録の車両識別子に対する登録導線をキャンセルします。
    case registrationCancelled
    /// 新規または既存プロフィールを保存します。
    case vehicleSaved(VehicleProfile)
    /// 解析画面からの専用設定パッチ保存（編集ドラフト非破壊）を要求します。
    case analysisPreferencesUpdated(
        vehicleID: VehicleID,
        preferences: VehicleAnalysisPreferences,
        completion: (@MainActor (Result<VehicleProfile, any Error>) -> Void)? = nil
    )
    /// 指定車両の編集を開始します。
    case editRequested(VehicleID)
    /// プロフィール編集を終了します。
    case editCancelled
    /// 編集中プロフィールへユーザーが選んだ写真を読み込みます。
    case photoSelected(URL)
    /// 編集中プロフィールの設定済み写真を削除します。
    case photoRemoved
    /// 指定車両と車両に紐づく全セッションを削除します。
    case vehicleDeleted(VehicleID)
    /// 同期先から車両一覧を再読込します。
    case refreshRequested
    /// 指定車両の対応 PID 収集設定を開きます。
    case pidSettingsRequested(VehicleID)
    /// 1件の PID 収集選択を変更します。
    case pidCollectionChanged(OBDPIDRequest, Bool)
    /// PID 収集設定を閉じます。
    case pidSettingsClosed
    /// 接続セッションが始まった・続行に採用された・終わったことを通知します。
    ///
    /// `isSessionActive` は、通知の時点で現在の接続セッションがあるかどうかです。
    case connectionSessionActivityChanged(isSessionActive: Bool)
    /// 未登録車両として開始・継続された接続セッションの識別観測を通知します。
    case unregisteredSessionIdentificationChanged(VehicleIdentificationSnapshot?)
}
