import Foundation
import ZD8Domain

/// 車両識別、登録、一覧編集の現在状態です。
struct VehicleManagementState: Equatable {
    /// 車両管理ワークフローの現在段階です。
    enum Phase: Equatable {
        /// アカウント確定前または操作待ちです。
        case idle
        /// 同期先から一覧を読み込んでいます。
        case loading
        /// OBD から識別情報を取得しています。
        case identifying
        /// 未登録 VIN と全取得情報の確認を待っています。
        case confirmingIdentification
        /// 新規車両の入力を待っています。
        case registering
        /// 既存車両の編集を待っています。
        case editing
        /// 登録済み車両へ接続を引き渡せる状態です。
        case readyToConnect
        /// OBD 識別が未提供または処理に失敗しました。
        case failed
    }

    /// 新規登録が開始された導線種別です。
    enum RegistrationOrigin: Equatable, Sendable {
        /// HOME 接続時の OBD 識別確認から開始しました。
        case connectionIdentification
        /// 未登録ログの観測 VIN 警告から開始しました。
        case observedVIN
        /// Garage 画面の「車両を追加」から手動で開始しました。
        case garageManual
        /// 未登録接続中の途中登録導線から開始しました。
        case unregisteredConnection
    }

    /// 現在のワークフロー段階です。
    var phase: Phase = .idle
    /// アカウントに属する登録車両です。
    var vehicles: [VehicleProfile] = []
    /// 確認中の OBD 識別観測です。
    var pendingIdentification: VehicleIdentificationSnapshot?
    /// 現在進行中の未登録接続で取得した識別観測です（途中登録時の整合確認・引継に使用）。
    var activeUnregisteredIdentification: VehicleIdentificationSnapshot?
    /// 編集中の車両プロフィールです。
    var editingVehicle: VehicleProfile?
    /// 現在の編集セッションを一意に識別し、写真選択時のドラフト上書きを防ぐ ID です。
    var editingSessionID: UUID?
    /// 新規登録時の開始導線です。編集中・待機中は `nil` です。
    var registrationOrigin: RegistrationOrigin?
    /// 写真選択・写真削除をエディタ側へ確実に差分通知するための世代番号です。
    var photoRevision: UInt = 0
    /// 保存処理の実行中フラグ（二重送信防止・インジケータ表示用）です。
    var isSaving = false
    /// 削除処理の実行中フラグ（連打による多重削除防止用）です。
    var isDeleting = false
    /// エディタ画面内に表示する保存・写真取込失敗のローカライズキーです。
    var editorFailureKey: String?
    /// 接続対象として確定した登録車両です。
    var connectionVehicle: VehicleProfile?
    /// 現在の識別または再試行で使用する OBD 物理終端です。
    var connectionEndpoint: OBDConnectionEndpoint?
    /// 一覧または OBD 識別画面の失敗を説明するローカライズキーです。
    var failureKey: String?
    /// 直近の OBD 識別失敗で完了できなかった型付き段階です。
    var identificationFailureStage: VehicleIdentificationError.Stage?
    /// GRDB または同期先から最後に読込を完了したかを示します。
    var hasLoadedVehicles = false
    /// PID 収集設定を表示している車両 ID です。
    var pidSettingsVehicleID: VehicleID?
    /// PID 収集設定へ表示する対応 PID 一覧です。
    var pidSelectionItems: [VehiclePIDSelectionItem] = []
    /// 選択中車両における同一 `canonicalMetricKey` の手動採用元設定一覧です。
    var metricPreferences: [CanonicalMetricPreference] = []
    /// 手動 PID 再プローブの実行中フラグです。
    var isReprobingPIDs = false
    /// 手動 PID 再プローブ失敗時の PID 設定シート内インラインバナー用ローカライズキーです。
    var pidReprobeErrorKey: String?
    /// 手動 PID 再プローブ完了時等の PID 設定シート内インライン通知用ローカライズキーです。
    var pidReprobeNoticeKey: String?
    /// 登録車両ごとの接続・ログ集計です。
    var activityByVehicleID: [VehicleID: VehicleActivitySummary] = [:]
    /// 対応登録済みの車種専用 PID 型式です。
    var specialPIDModelCodeByVehicleID: [VehicleID: String] = [:]
    /// 車両諸元自動補完・書類 OCR・差分プレビューの一時状態です。
    var specificationLookup = VehicleSpecificationLookupState()

    /// iOS の Home タブを車両識別・登録画面へ切り替えるべきかを返します。
    ///
    /// 責務: OBD 識別中・確認待ち・識別失敗時のみ `true` とし、単一モーダルで提示する登録・編集や
    /// Garage 一覧の同期・保存・削除失敗で Home タブが乗っ取られないようにします。
    var shouldPresentRegistrationInHome: Bool {
        switch phase {
        case .identifying, .confirmingIdentification, .failed:
            return true
        case .registering, .idle, .loading, .editing, .readyToConnect:
            return false
        }
    }

    /// 保存または削除の永続化処理が進行中かどうかを返します。
    ///
    /// 責務: 二重送信や保存・削除の競合および編集・識別割り込みを防ぐ共通判定を提供します。
    var isPersistenceBusy: Bool {
        isSaving || isDeleting
    }

    /// 新規登録または既存編集の画面を開いているかどうかを返します。
    ///
    /// 責務: 編集開始後に進行中の一覧読込タスクを確実に停止するための段階判定を提供します。
    var isEditingOrRegistering: Bool {
        phase == .editing || phase == .registering
    }

    /// 一覧再読込を開始できる状態かどうかを返します。
    ///
    /// 責務: 編集中・諸元補完中や保存・削除中に自動・手動の一覧読込が割り込まないよう判定します。
    var canStartRefresh: Bool {
        phase == .idle
            && editingVehicle == nil
            && !isPersistenceBusy
            && !specificationLookup.isSheetPresented
            && !specificationLookup.phase.isBusy
    }

    /// 読込結果を現在状態へ上書き反映してよいかどうかを返します。
    ///
    /// 責務: 編集中・諸元補完中・登録中・識別中・確認中など別フローへ遷移済みの状態を古い同期結果で壊さないよう判定します。
    var canApplyLoadedOutcome: Bool {
        (phase == .loading || phase == .idle)
            && editingVehicle == nil
            && !isConnectionWorkflowActive
            && !specificationLookup.isSheetPresented
            && !specificationLookup.phase.isBusy
    }

    /// 接続時の OBD 識別またはその直後の登録フローが進行中かどうかを返します。
    ///
    /// 責務: 前面復帰時の自動一覧再読込が、接続識別や Home 由来登録を中断しないよう判定します。
    var isConnectionWorkflowActive: Bool {
        phase == .identifying
            || phase == .confirmingIdentification
            || (phase == .registering && registrationOrigin == .connectionIdentification)
    }

    /// OBD 車両識別の実行中であり、ユーザー操作で識別を中断できるかどうかを返します。
    ///
    /// 責務: `.identifying` 段階のときだけ `true` とし、一覧読込や他段階では識別キャンセル導線を表示しないよう判定します。
    var canCancelIdentification: Bool {
        phase == .identifying
    }

    /// 選択中車両の `canonicalMetricKey` ごとの手動採用元要求辞書を返します。
    ///
    /// 責務: 保存済み `metricPreferences` を決定的順序（更新日時が新しい方を優先）で参照用辞書へ変換します。
    var metricPreferenceMap: [String: OBDPIDRequest] {
        let sorted = metricPreferences.sorted {
            if $0.updatedAt != $1.updatedAt {
                return $0.updatedAt < $1.updatedAt
            }
            return $0.canonicalMetricKey < $1.canonicalMetricKey
        }
        var map: [String: OBDPIDRequest] = [:]
        for preference in sorted where !preference.canonicalMetricKey.isEmpty {
            map[preference.canonicalMetricKey] = preference.preferredRequest
        }
        return map
    }
}

/// Garage へ表示する1台分の接続・ログ集計です。
struct VehicleActivitySummary: Equatable, Sendable {
    /// 記録済み接続セッション件数です。
    let sessionCount: Int
    /// 最後にログを記録した日時です。
    let lastLoggedAt: Date?
    /// 全セッションの記録済み走行時間です。
    let totalRecordedDuration: TimeInterval
    /// 正常終了しなかったセッション件数です。
    let interruptedCount: Int
    /// 現在進行中の接続セッションがあるかを示します。
    let isConnected: Bool
    /// Garage へ表示できる直近セッションの累積走行距離です。
    let latestOdometerKilometers: Double?
    /// 累積走行距離を車種専用 PID から取得した場合の型式です。
    let odometerModelCode: String?

    /// ログ未記録の初期集計を生成します。
    ///
    /// 責務: Garage 表示用アクティビティを履歴なしの安全なゼロ値で初期化します。
    /// - Parameters:
    ///   - sessionCount: 記録済み接続セッション件数。
    ///   - lastLoggedAt: 最後にログを記録した日時。
    ///   - totalRecordedDuration: 全セッションの記録済み走行時間。
    ///   - interruptedCount: 正常終了しなかったセッション件数。
    ///   - isConnected: 現在進行中の接続セッションがあるか。
    ///   - latestOdometerKilometers: Garage へ表示する最新の累積走行距離。
    ///   - odometerModelCode: 累積走行距離を車種専用 PID から取得した場合の型式。
    init(
        sessionCount: Int = 0,
        lastLoggedAt: Date? = nil,
        totalRecordedDuration: TimeInterval = 0,
        interruptedCount: Int = 0,
        isConnected: Bool = false,
        latestOdometerKilometers: Double? = nil,
        odometerModelCode: String? = nil
    ) {
        self.sessionCount = sessionCount
        self.lastLoggedAt = lastLoggedAt
        self.totalRecordedDuration = totalRecordedDuration
        self.interruptedCount = interruptedCount
        self.isConnected = isConnected
        self.latestOdometerKilometers = latestOdometerKilometers
        self.odometerModelCode = odometerModelCode
    }
}

/// 車両設定画面へ表示する1件の対応 PID 収集選択です。
struct VehiclePIDSelectionItem: Equatable, Identifiable, Sendable {
    /// Service/PID 識別子です。
    let id: OBDPIDRequest
    /// PID テーブルに定義がある場合の名称キーです。
    let nameKey: String?
    /// 継続収集の有効状態です。
    var isEnabled: Bool
    /// 車種専用 PID の場合に表示する型式です。
    let vehicleModelCode: String?
    /// 3 段フォールバックで解決した 5 系統カテゴリです（未分類時は `nil`）。
    let category: OBDPIDCategory?
    /// 同義指標統合用の共通指標キーです。
    let canonicalMetricKey: String?
    /// 定義の校正・検証状態です。
    let verificationStatus: OBDPIDVerificationStatus
    /// ポーリング更新頻度階層です。
    let pollingTier: OBDPIDPollingTier
    /// 定義の配信元区分です（定義未登録時は `nil`）。
    let masterSource: OBDPIDMasterSource?
    /// 同一 `canonicalMetricKey` 内の優先度です（大きいほど優先）。
    let priority: Int
    /// 定義の改訂番号です。
    let revision: Int
    /// 廃止済み定義かどうかです。
    let isDeprecated: Bool

    /// 特定車両専用の拡張 PID かどうかを返します（`CanonicalMetricResolutionPolicy` と同一判定）。
    ///
    /// 責務: `header != nil` かつ有効な型式コードを持つ場合に車種専用 PID と判定します。
    var isVehicleSpecific: Bool {
        id.header != nil && VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode) != nil
    }

    /// 対応 PID 選択項目を生成します。
    ///
    /// 責務: 既存 4 引数呼び出し互換を保ちつつ、5 系統・重複・負荷・実験状態の表示メタデータを初期化します。
    /// - Parameters:
    ///   - id: Service/PID/ヘッダー要求識別子。
    ///   - nameKey: 定義がある場合の名称ローカライズキー。
    ///   - isEnabled: 継続収集の有効状態。
    ///   - vehicleModelCode: 車種専用 PID の場合の型式コード。
    ///   - category: 明示カテゴリ（省略時は `OBDPIDCategoryResolver.resolveOptional` で解決）。
    ///   - canonicalMetricKey: 共通指標キー。
    ///   - verificationStatus: 校正・検証状態（既定は `.verified`）。
    ///   - pollingTier: ポーリング頻度階層（既定は `.normal`）。
    ///   - masterSource: 配信元区分（既定は `nil`）。
    ///   - priority: 同義指標内優先度（既定は `1`）。
    ///   - revision: 定義改訂番号（既定は `0`）。
    ///   - isDeprecated: 廃止済みフラグ（既定は `false`）。
    init(
        id: OBDPIDRequest,
        nameKey: String?,
        isEnabled: Bool,
        vehicleModelCode: String?,
        category: OBDPIDCategory? = nil,
        canonicalMetricKey: String? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        pollingTier: OBDPIDPollingTier = .normal,
        masterSource: OBDPIDMasterSource? = nil,
        priority: Int = 1,
        revision: Int = 0,
        isDeprecated: Bool = false
    ) {
        self.id = id
        self.nameKey = nameKey
        self.isEnabled = isEnabled
        self.vehicleModelCode = vehicleModelCode
        self.category = category ?? OBDPIDCategoryResolver.resolveOptional(
            canonicalMetricKey: canonicalMetricKey,
            explicitCategory: nil,
            request: id
        )
        self.canonicalMetricKey = canonicalMetricKey
        self.verificationStatus = verificationStatus
        self.pollingTier = pollingTier
        self.masterSource = masterSource
        self.priority = priority
        self.revision = revision
        self.isDeprecated = isDeprecated
    }
}
