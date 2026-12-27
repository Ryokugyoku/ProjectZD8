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
    /// 進行中の車両識別または未登録の車両識別子に対する登録導線をキャンセルします。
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
    /// 編集中プロフィールへ写真ライブラリ等で得た画像データを反映します。
    case photoDataSelected(Data)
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
    /// 同一 `canonicalMetricKey` グループ全体の収集選択を変更します。
    case pidMetricGroupCollectionChanged(canonicalMetricKey: String, isEnabled: Bool)
    /// 同一 `canonicalMetricKey` 候補のうち採用する PID 要求を手動選択します。
    case selectPIDMetricPreference(vehicleID: VehicleID, canonicalMetricKey: String, request: OBDPIDRequest)
    /// PID 設定画面からの実験的 PID 収集設定パッチ保存（編集ドラフト非破壊）を要求します。
    case experimentalCollectionUpdated(
        vehicleID: VehicleID,
        isEnabled: Bool,
        completion: (@MainActor (Result<VehicleProfile, any Error>) -> Void)? = nil
    )
    /// 非記録中に指定車両の対応 PID を手動再プローブします。
    case reprobeVehiclePIDs(vehicleID: VehicleID, isConnectionActive: Bool)
    /// 進行中の手動 PID 再プローブをキャンセルします。
    case cancelVehiclePIDReprobe
    /// PID 収集設定を閉じます。
    case pidSettingsClosed
    /// 接続セッションが始まった・続行に採用された・終わったことを通知します。
    ///
    /// `isSessionActive` は、通知の時点で現在の接続セッションがあるかどうかです。
    case connectionSessionActivityChanged(isSessionActive: Bool)
    /// 未登録車両として開始・継続された接続セッションの識別観測を通知します。
    case unregisteredSessionIdentificationChanged(VehicleIdentificationSnapshot?)
    /// 車両諸元自動補完・書類 OCR シートを開きます（任意で現在の編集中ドラフトを比較基準に渡します）。
    case specificationLookupSheetPresented(currentProfile: VehicleProfile? = nil)
    /// 車両諸元自動補完・書類 OCR シートを閉じ、進行中の補完タスクを中止します。
    case specificationLookupSheetDismissed
    /// オフライン車種辞書・非 PII 外部ナレッジ検索による諸元検索を実行します。
    case specificationCatalogSearchRequested(
        query: VehicleSpecificationQuery? = nil,
        currentProfile: VehicleProfile? = nil
    )
    /// 明示同意に基づき 17 桁 VIN を米国 NHTSA vPIC へ送信して諸元を照会します。
    case nhtsaVINLookupRequested(
        vin: String,
        currentProfile: VehicleProfile? = nil
    )
    /// ユーザーが貼付した HTTPS URL の本文を取得し、諸元候補を構造化抽出します。
    case webPageURLSpecificationExtractionRequested(
        urlText: String,
        currentProfile: VehicleProfile? = nil
    )
    /// ユーザーが貼付した選択テキスト（および任意の参照元 URL）から諸元候補を構造化抽出します。
    case pastedTextSpecificationExtractionRequested(
        text: String,
        sourceURLText: String? = nil,
        currentProfile: VehicleProfile? = nil
    )
    /// 書類画像または PDF から OCR・構造化抽出による諸元補完を実行します。
    case specificationDocumentOCRRequested(
        source: VehicleDocumentSource,
        currentProfile: VehicleProfile? = nil
    )
    /// 補完候補1件を選択して確認・差分プレビューを生成します。
    case specificationSuggestionSelected(
        VehicleSpecificationSuggestion,
        currentProfile: VehicleProfile? = nil
    )
    /// 差分プレビュー内の指定項目の採用選択を切り替えます。
    case specificationDiffFieldToggled(VehicleSpecificationDiffPreview.Field)
    /// 差分プレビュー内の採用可能な全項目を一括選択または全解除します。
    case specificationDiffAllSelectionChanged(isSelected: Bool)
    /// 差分プレビューの採用項目だけを編集中ドラフトへ適用して補完シートを閉じます。
    case specificationDiffApplied
    /// 差分プレビューから候補一覧・検索画面へ戻ります。
    case specificationDiffReturned
    /// 進行中の諸元補完・OCR 処理をキャンセルします。
    case specificationLookupCancelled
    /// 諸元補完シート内のエラー表示を消去します。
    case specificationLookupErrorCleared
}
