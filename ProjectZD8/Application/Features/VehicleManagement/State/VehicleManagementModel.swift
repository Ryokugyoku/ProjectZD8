import Foundation
import Observation
import ZD8Domain

/// 車両一覧、OBD識別確認、登録編集を永続化とOBD識別へ結び付けます。
@MainActor
@Observable
final class VehicleManagementModel {
    /// Platform が描画する現在状態です。
    var state: VehicleManagementState
    /// 車両の読込、保存、削除を行う永続化境界です。
    @ObservationIgnored let repository: any VehicleRepository
    /// 接続操作を同種の車両識別子照合へ変換するユースケースです。
    @ObservationIgnored let identifyForConnection: IdentifyVehicleForConnectionUseCase
    /// ユーザーが選択した画像を読み込む境界です。
    @ObservationIgnored let photoImporter: any VehiclePhotoImportPort
    /// オフライン車種辞書および VIN 判定による諸元検索境界です。
    @ObservationIgnored let specificationLookupPort: any VehicleSpecificationLookupPort
    /// 車両書類から PII 除去済みテキストを抽出する OCR 境界です。
    @ObservationIgnored let documentOCRPort: any VehicleDocumentOCRPort
    /// 非 PII テキストから車両諸元候補を構造化抽出する境界です。
    @ObservationIgnored let specificationExtractionPort: any VehicleSpecificationExtractionPort
    /// 検証済み HTTPS Web ページ本文を取得する境界です。
    @ObservationIgnored let webPageTextFetchPort: any VehicleWebPageTextFetchPort
    /// 現在のアカウント設定言語に対応するロケール提供クロージャです。
    @ObservationIgnored let localeProvider: @Sendable () -> Locale
    /// 車両別対応 PID 収集設定と車種専用 PID 登録状態を状態へ反映する処理です。
    @ObservationIgnored let pidSettings: VehiclePIDSettingsFlow
    /// 非記録中の手動 PID 再プローブを実行する疎結合ポートです。
    @ObservationIgnored let pidReprobePort: (any VehiclePIDReprobePort)?
    /// 新規登録・編集の入力開始と終了を状態へ反映する処理です。
    @ObservationIgnored let profileEditing = VehicleProfileEditingFlow()
    /// 同期・保存・削除・途中登録判定を担う補助です。
    @ObservationIgnored let persistenceFlow: VehiclePersistenceFlow
    /// Public DB 共通 PID マスタを型式別差分同期するユースケースです。
    @ObservationIgnored let synchronizePublicPIDMaster: SynchronizePublicPIDMasterUseCase?
    /// 接続履歴を車両別の軽量集計へ変換するユースケースです。
    @ObservationIgnored let loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase?
    /// 車両関連セッション削除後に履歴表示へ再読込を通知する処理です。
    @ObservationIgnored let vehicleSessionsDidDelete: @MainActor () -> Void
    /// 車両関連整備記録削除後に整備表示へ再読込を通知する処理です。
    @ObservationIgnored let vehicleMaintenanceDidDelete: @MainActor () -> Void
    /// 接続対象車両、終端、編集前の OBD 識別観測を Logging と監視開始へ通知する処理です。
    @ObservationIgnored let connectionVehicleDidResolve: @MainActor (
        VehicleProfile,
        OBDConnectionEndpoint,
        VehicleIdentificationSnapshot
    ) -> Void
    /// 未登録車両の接続中に新規登録された車両を現在セッションとテレメトリへ通知する処理です。
    @ObservationIgnored let unregisteredConnectionVehicleDidRegister: @MainActor (VehicleProfile) -> Void
    /// 接続中の登録済み車両が更新されたことを現在セッション・テレメトリへ通知する処理です。
    @ObservationIgnored let registeredVehicleDidUpdate: @MainActor (VehicleProfile) -> Void
    /// 新規登録した車両をアカウントと共に通知し、観測 VIN が一致する未割当セッションへ紐付ける処理です。
    @ObservationIgnored let vehicleDidRegister: @MainActor (VehicleProfile, String) throws -> Void
    /// 接続のための車両識別がアダプターへ接続し始めることを通知する処理です。
    @ObservationIgnored let connectionIdentificationWillBegin: @MainActor () -> Void
    /// 接続のための車両識別が終わったことを通知する処理です。
    @ObservationIgnored let connectionIdentificationDidEnd: @MainActor () -> Void
    /// 識別した車両が未登録のとき、車両なしで接続を始めるよう通知する処理です。
    @ObservationIgnored let unregisteredConnectionDidStart: @MainActor (
        OBDConnectionEndpoint,
        VehicleIdentificationSnapshot
    ) -> Void
    /// 手動接続識別、手動 PID 再プローブ、ライブ PID 探索のいずれがアダプター占有を保持しているかを示します。
    enum AdapterOccupancyOwner: Equatable {
        case identification(UInt64)
        case pidReprobe(UInt64)
        case pidDiscovery(UInt64)
    }

    /// 現在の車両を所有する Apple アカウント識別子です。
    @ObservationIgnored var accountIdentifier: String?
    /// アカウント切替ごとに更新し、古い世代の非同期結果を破棄するための世代番号です。
    @ObservationIgnored var accountGeneration: UInt = 0
    /// 手動接続識別要求ごとに更新し、タスク完了時・キャンセル時の世代一致を判定する番号です。
    @ObservationIgnored var identificationGeneration: UInt64 = 0
    /// 新規接続識別タスク起動ごとに更新し、完了・破棄時の `identificationTask` 参照一致を判定するトークンです。
    @ObservationIgnored var activeIdentificationTaskToken: UInt64 = 0
    /// 再プローブ要求・キャンセル・シート閉鎖ごとに更新し、古い再プローブ結果を破棄するための世代番号です。
    @ObservationIgnored var reprobeGeneration: UInt64 = 0
    /// 新規再プローブタスク起動ごとに更新し、完了・破棄時の `reprobeTask` 参照一致を判定するトークンです。
    @ObservationIgnored var activeReprobeTaskToken: UInt64 = 0
    @ObservationIgnored var loadTask: Task<Void, Never>?
    @ObservationIgnored var uploadTargetsTask: Task<Void, Never>?
    @ObservationIgnored var identificationTask: Task<Void, Never>?
    @ObservationIgnored var persistenceTask: Task<Void, Never>?
    @ObservationIgnored var photoImportTask: Task<Void, Never>?
    @ObservationIgnored var specificationLookupTask: Task<Void, Never>?
    @ObservationIgnored var documentOCRTask: Task<Void, Never>?
    @ObservationIgnored var webSpecificationLookupTask: Task<Void, Never>?
    @ObservationIgnored var reprobeTask: Task<Void, Never>?
    /// 解析設定・実験的 PID 収集設定などの編集ドラフト非破壊パッチ保存タスクをアカウント切替・破棄時に一括キャンセルするため保持します。
    @ObservationIgnored var analysisPreferencesTasks: [UUID: Task<Void, Never>] = [:]
    /// 型式コード単位で Public DB 共通 PID マスタ同期を重複排除・キャンセル管理するタスク辞書です。
    @ObservationIgnored var publicMasterSyncTasks: [String: Task<Void, Never>] = [:]
    /// アカウント単位で読込・保存・削除タスクを直列待機するための最後尾タスクです。
    @ObservationIgnored var storageTasksByAccount: [String: Task<Void, Never>] = [:]
    /// アカウント単位でバックグラウンドアップロードタスクを待機するための参照です。
    @ObservationIgnored var uploadTasksByAccount: [String: Task<Void, Never>] = [:]
    /// 手動接続のための車両識別によるアダプター占有を通知中かどうかを示します。
    @ObservationIgnored var isConnectionIdentificationActive = false
    /// 現在アダプター占有を保持または引き継ぎ待機している実行主体です。
    @ObservationIgnored var adapterOccupancyOwner: AdapterOccupancyOwner?
    /// ライブ PID 探索がアダプター占有または探索タスクを実行中かを返す判定クロージャです。
    @ObservationIgnored var isPIDDiscoveryActive: @MainActor () -> Bool
    /// 進行中のライブ PID 探索へ停止を要求し、通信停止およびセッション解放完了まで待機するクロージャです。
    @ObservationIgnored var cancelPIDDiscoveryAndWait: @MainActor () async -> Void

    /// 初期状態、注入済み境界、車両確定通知先を使ってモデルを生成します。
    ///
    /// 責務: 車両管理状態を永続化、OBD 識別、画像取込、同期・削除の各境界へ結び付けます。
    init(
        state: VehicleManagementState,
        repository: any VehicleRepository,
        identifyForConnection: IdentifyVehicleForConnectionUseCase,
        photoImporter: any VehiclePhotoImportPort,
        specificationLookupPort: any VehicleSpecificationLookupPort,
        documentOCRPort: any VehicleDocumentOCRPort,
        specificationExtractionPort: any VehicleSpecificationExtractionPort,
        webPageTextFetchPort: any VehicleWebPageTextFetchPort,
        localeProvider: @escaping @Sendable () -> Locale,
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        pidMetricPreferenceRepository: (any VehiclePIDMetricPreferenceRepository)? = nil,
        pidReprobePort: (any VehiclePIDReprobePort)? = nil,
        loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase? = nil,
        deleteVehicleWithSessions: DeleteVehicleWithSessionsUseCase? = nil,
        synchronizeVehicles: SynchronizeVehiclesUseCase? = nil,
        synchronizePublicPIDMaster: SynchronizePublicPIDMasterUseCase? = nil,
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void = {},
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void = {},
        connectionVehicleDidResolve: @escaping @MainActor (
            VehicleProfile,
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void = { _, _, _ in },
        unregisteredConnectionDidStart: @escaping @MainActor (
            OBDConnectionEndpoint,
            VehicleIdentificationSnapshot
        ) -> Void = { _, _ in },
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void = {},
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void = {},
        isPIDDiscoveryActive: @escaping @MainActor () -> Bool = { false },
        cancelPIDDiscoveryAndWait: @escaping @MainActor () async -> Void = {}
    ) {
        self.state = state
        self.repository = repository
        self.identifyForConnection = identifyForConnection
        self.photoImporter = photoImporter
        self.specificationLookupPort = specificationLookupPort
        self.documentOCRPort = documentOCRPort
        self.specificationExtractionPort = specificationExtractionPort
        self.webPageTextFetchPort = webPageTextFetchPort
        self.localeProvider = localeProvider
        self.pidSettings = VehiclePIDSettingsFlow(
            pidCapabilityRepository: pidCapabilityRepository,
            pidDefinitionRepository: pidDefinitionRepository,
            metricPreferenceRepository: pidMetricPreferenceRepository
        )
        self.pidReprobePort = pidReprobePort
        self.persistenceFlow = VehiclePersistenceFlow(
            repository: repository,
            synchronizeVehicles: synchronizeVehicles,
            deleteVehicleWithSessions: deleteVehicleWithSessions
        )
        self.synchronizePublicPIDMaster = synchronizePublicPIDMaster
        self.loadVehicleActivitySummaries = loadVehicleActivitySummaries
        self.vehicleSessionsDidDelete = vehicleSessionsDidDelete
        self.vehicleMaintenanceDidDelete = vehicleMaintenanceDidDelete
        self.connectionVehicleDidResolve = connectionVehicleDidResolve
        self.unregisteredConnectionDidStart = unregisteredConnectionDidStart
        self.unregisteredConnectionVehicleDidRegister = unregisteredConnectionVehicleDidRegister
        self.registeredVehicleDidUpdate = registeredVehicleDidUpdate
        self.vehicleDidRegister = vehicleDidRegister
        self.connectionIdentificationWillBegin = connectionIdentificationWillBegin
        self.connectionIdentificationDidEnd = connectionIdentificationDidEnd
        self.isPIDDiscoveryActive = isPIDDiscoveryActive
        self.cancelPIDDiscoveryAndWait = cancelPIDDiscoveryAndWait
    }

    /// 実行中の車両管理タスクをすべて破棄し、未解放の識別占有があれば終了を通知します。
    isolated deinit {
        loadTask?.cancel()
        uploadTargetsTask?.cancel()
        identificationTask?.cancel()
        persistenceTask?.cancel()
        photoImportTask?.cancel()
        specificationLookupTask?.cancel()
        documentOCRTask?.cancel()
        webSpecificationLookupTask?.cancel()
        reprobeTask?.cancel()
        analysisPreferencesTasks.values.forEach { $0.cancel() }
        publicMasterSyncTasks.values.forEach { $0.cancel() }
        if isConnectionIdentificationActive { connectionIdentificationDidEnd() }
    }

    /// 1件の型付き操作を車両管理状態と副作用へ反映します。
    ///
    /// 責務: 車両管理操作を、識別・登録編集・PID 設定・非同期の永続化ワークフローのいずれかへ振り分けます。
    /// - Parameter action: Platform または App から通知された操作。
    func send(_ action: VehicleManagementAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case .identifyRequested, .identificationRetryRequested: startIdentification(for: action)
        case .identificationConfirmed, .observedVINRegistrationRequested,
             .manualRegistrationRequested, .unregisteredConnectionRegistrationRequested,
             .editRequested, .photoDataSelected, .photoRemoved:
            applyProfileEditingAction(action)
        case let .linkPendingIdentificationToExistingVehicle(vehicleID):
            startPendingIdentificationMerge(into: vehicleID)
        case .unregisteredConnectionConfirmed: confirmUnregisteredConnection()
        case .registrationCancelled, .editCancelled: cancelEditingAndIdentification(for: action)
        case .pidSettingsRequested,
             .pidCollectionChanged,
             .pidMetricGroupCollectionChanged,
             .selectPIDMetricPreference,
             .experimentalCollectionUpdated,
             .reprobeVehiclePIDs,
             .cancelVehiclePIDReprobe,
             .pidSettingsClosed:
            handlePIDSettingsAction(action)
        case .vehicleSaved, .photoSelected, .vehicleDeleted, .refreshRequested: startPersistenceWorkflow(for: action)
        default: handleAuxiliaryAction(action)
        }
    }

    /// 現在のアカウント識別子と世代番号が開始時点と一致し、未キャンセルであるかを返します。
    ///
    /// 責務: 非同期処理の前後でアカウント切替やタスク取消が発生していないかを判定します。
    func isCurrentAccount(_ expectedAccount: String, generation expectedGeneration: UInt) -> Bool {
        !Task.isCancelled && accountGeneration == expectedGeneration && accountIdentifier == expectedAccount
    }

    /// 現在の占有オーナーがライブ PID 探索であるかどうかを返します。
    var isPIDDiscoveryOccupancyOwner: Bool {
        if case .pidDiscovery = adapterOccupancyOwner { return true }
        return false
    }

    /// 指定世代のライブ PID 探索に対してアダプター占有の取得を試みます。
    ///
    /// 責務: 車両識別・登録確認・手動再プローブと競合していない場合のみ占有を開始し、`willBegin` 通知を発火します。
    /// - Parameter generation: 探索セッションを識別する世代番号。
    /// - Returns: 占有を取得できた場合は `true`、他のアクティブ操作と競合した場合は `false`。
    @discardableResult
    func acquirePIDDiscoveryOccupancy(generation: UInt64) -> Bool {
        guard identificationTask == nil,
              reprobeTask == nil,
              state.phase != .identifying,
              state.phase != .confirmingIdentification,
              state.phase != .registering else {
            return false
        }
        switch adapterOccupancyOwner {
        case .identification, .pidReprobe:
            return false
        case .pidDiscovery, nil:
            if isConnectionIdentificationActive && adapterOccupancyOwner == nil {
                return false
            }
        }
        beginAdapterOccupancy(for: .pidDiscovery(generation))
        return true
    }

    /// 指定世代のライブ PID 探索によるアダプター占有解放を試みます。
    ///
    /// 責務: 通信停止およびセッション解放ドレイン完了後に呼び出し、識別・再プローブ・新世代探索が走っていない場合のみ占有を終了します。
    /// - Parameter generation: 解放する探索セッションの世代番号。
    func releasePIDDiscoveryOccupancy(generation: UInt64) {
        releaseAdapterOccupancyIfUnused(owner: .pidDiscovery(generation))
    }
}
