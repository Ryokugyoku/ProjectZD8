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
    @ObservationIgnored private let repository: any VehicleRepository
    /// 接続操作を同種の車両識別子照合へ変換するユースケースです。
    @ObservationIgnored private let identifyForConnection: IdentifyVehicleForConnectionUseCase
    /// ユーザーが選択した画像を読み込む境界です。
    @ObservationIgnored private let photoImporter: any VehiclePhotoImportPort
    /// 車両別対応 PID 収集設定と車種専用 PID 登録状態を状態へ反映する処理です。
    @ObservationIgnored private let pidSettings: VehiclePIDSettingsFlow
    /// 新規登録・編集の入力開始と終了を状態へ反映する処理です。
    @ObservationIgnored private let profileEditing = VehicleProfileEditingFlow()
    /// 同期・保存・削除・途中登録判定を担う補助です。
    @ObservationIgnored private let persistenceFlow: VehiclePersistenceFlow
    /// 接続履歴を車両別の軽量集計へ変換するユースケースです。
    @ObservationIgnored private let loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase?
    /// 車両関連セッション削除後に履歴表示へ再読込を通知する処理です。
    @ObservationIgnored private let vehicleSessionsDidDelete: @MainActor () -> Void
    /// 車両関連整備記録削除後に整備表示へ再読込を通知する処理です。
    @ObservationIgnored private let vehicleMaintenanceDidDelete: @MainActor () -> Void
    /// 接続対象車両、終端、編集前の OBD 識別観測を Logging と監視開始へ通知する処理です。
    @ObservationIgnored private let connectionVehicleDidResolve: @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void
    /// 未登録車両の接続中に新規登録された車両を現在セッションとテレメトリへ通知する処理です。
    @ObservationIgnored private let unregisteredConnectionVehicleDidRegister: @MainActor (VehicleProfile) -> Void
    /// 接続中の登録済み車両が更新されたことを現在セッション・テレメトリへ通知する処理です。
    @ObservationIgnored private let registeredVehicleDidUpdate: @MainActor (VehicleProfile) -> Void
    /// 新規登録した車両をアカウントと共に通知し、観測 VIN が一致する未割当セッションへ紐付ける処理です。
    @ObservationIgnored private let vehicleDidRegister: @MainActor (VehicleProfile, String) throws -> Void
    /// 接続のための車両識別がアダプターへ接続し始めることを通知する処理です。
    @ObservationIgnored private let connectionIdentificationWillBegin: @MainActor () -> Void
    /// 接続のための車両識別が終わったことを通知する処理です。
    @ObservationIgnored private let connectionIdentificationDidEnd: @MainActor () -> Void
    /// 識別した車両が未登録のとき、車両なしで接続を始めるよう通知する処理です。
    @ObservationIgnored private let unregisteredConnectionDidStart: @MainActor (OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void
    /// 現在の車両を所有する Apple アカウント識別子です。
    @ObservationIgnored private var accountIdentifier: String?
    /// アカウント切替ごとに更新し、古い世代の非同期結果を破棄するための世代番号です。
    @ObservationIgnored private var accountGeneration: UInt = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var uploadTargetsTask: Task<Void, Never>?
    @ObservationIgnored private var identificationTask: Task<Void, Never>?
    @ObservationIgnored private var persistenceTask: Task<Void, Never>?
    @ObservationIgnored private var photoImportTask: Task<Void, Never>?
    /// アカウント単位で読込・保存・削除タスクを直列待機するための最後尾タスクです。
    @ObservationIgnored private var storageTasksByAccount: [String: Task<Void, Never>] = [:]
    /// アカウント単位でバックグラウンドアップロードタスクを待機するための参照です。
    @ObservationIgnored private var uploadTasksByAccount: [String: Task<Void, Never>] = [:]
    /// 手動接続のための車両識別によるアダプター占有を通知中かどうかを示します。
    @ObservationIgnored private var isConnectionIdentificationActive = false

    /// 初期状態、注入済み境界、車両確定通知先を使ってモデルを生成します。
    ///
    /// 責務: 車両管理状態を永続化、OBD 識別、画像取込、同期・削除の各境界へ結び付けます。
    init(
        state: VehicleManagementState,
        repository: any VehicleRepository,
        identifyForConnection: IdentifyVehicleForConnectionUseCase,
        photoImporter: any VehiclePhotoImportPort,
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase? = nil,
        deleteVehicleWithSessions: DeleteVehicleWithSessionsUseCase? = nil,
        synchronizeVehicles: SynchronizeVehiclesUseCase? = nil,
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void = {},
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void = {},
        connectionVehicleDidResolve: @escaping @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _, _ in },
        unregisteredConnectionDidStart: @escaping @MainActor (OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _ in },
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void = {},
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void = {}
    ) {
        self.state = state
        self.repository = repository
        self.identifyForConnection = identifyForConnection
        self.photoImporter = photoImporter
        self.pidSettings = VehiclePIDSettingsFlow(pidCapabilityRepository: pidCapabilityRepository, pidDefinitionRepository: pidDefinitionRepository)
        self.persistenceFlow = VehiclePersistenceFlow(
            repository: repository,
            synchronizeVehicles: synchronizeVehicles,
            deleteVehicleWithSessions: deleteVehicleWithSessions
        )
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
    }

    /// 実行中の車両管理タスクをすべて破棄し、未解放の識別占有があれば終了を通知します。
    isolated deinit {
        loadTask?.cancel()
        uploadTargetsTask?.cancel()
        identificationTask?.cancel()
        persistenceTask?.cancel()
        photoImportTask?.cancel()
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
             .editRequested, .photoRemoved:
            applyProfileEditingAction(action)
        case .unregisteredConnectionConfirmed: confirmUnregisteredConnection()
        case .registrationCancelled, .editCancelled: cancelEditingAndIdentification(for: action)
        case .pidSettingsRequested, .pidCollectionChanged, .pidSettingsClosed: pidSettings.apply(action, to: &state)
        case .vehicleSaved, .photoSelected, .vehicleDeleted, .refreshRequested: startPersistenceWorkflow(for: action)
        case let .connectionSessionActivityChanged(isSessionActive):
            loadActivitySummaries(for: accountIdentifier)
            persistenceFlow.applySessionActivityChanged(
                isSessionActive: isSessionActive,
                accountIdentifier: accountIdentifier,
                to: &state
            )
        case let .unregisteredSessionIdentificationChanged(snapshot):
            state.activeUnregisteredIdentification = snapshot
        }
    }

    /// 登録・編集開始および写真削除操作を適用し、必要な進行中タスクを停止します。
    ///
    /// 責務: 写真削除時は取込タスクを停止し、編集・登録開始時は一覧読込タスクを停止して競合を防ぎます。
    private func applyProfileEditingAction(_ action: VehicleManagementAction) {
        if case .photoRemoved = action {
            photoImportTask?.cancel()
            photoImportTask = nil
        }
        profileEditing.apply(action, to: &state)
        if state.isEditingOrRegistering {
            loadTask?.cancel()
            loadTask = nil
        }
    }

    /// 指定アクションから OBD 終端を取り出し、車両識別タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 新規識別・再試行で有効な接続終端がある時に既存タスクを取り消し、現在世代の識別処理を起動します。
    private func startIdentification(for action: VehicleManagementAction) {
        let endpoint = if case let .identifyRequested(requested) = action { requested } else { state.connectionEndpoint }
        guard let endpoint,
              let expectedAccount = accountIdentifier,
              !state.isPersistenceBusy,
              state.phase != .identifying else { return }
        loadTask?.cancel(); loadTask = nil
        let expectedGeneration = accountGeneration
        identificationTask?.cancel()
        identificationTask = Task { [weak self] in
            await self?.identifyVehicle(using: endpoint, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        }
    }

    /// 登録や編集のキャンセル操作を反映し、関連タスクと識別占有を解放します。
    ///
    /// 責務: 進行中の写真取込・保存タスクを停止し、編集状態クリアと手動アダプター占有の終了をまとめて行います。
    private func cancelEditingAndIdentification(for action: VehicleManagementAction) {
        photoImportTask?.cancel()
        photoImportTask = nil
        persistenceTask?.cancel()
        persistenceTask = nil
        profileEditing.apply(action, to: &state)
        setConnectionIdentificationActive(false)
    }

    /// 確認待ちの未登録車両について、登録せずに未登録接続・記録を開始します。
    ///
    /// 責務: 保持中の接続終端と識別観測で未登録接続を開始し、未登録識別コンテキストへ引き継いで一時状態を片付けます。
    private func confirmUnregisteredConnection() {
        guard state.phase == .confirmingIdentification,
              let snapshot = state.pendingIdentification,
              let endpoint = state.connectionEndpoint else { return }
        unregisteredConnectionDidStart(endpoint, snapshot)
        setConnectionIdentificationActive(false)
        profileEditing.apply(.unregisteredConnectionConfirmed, to: &state)
    }

    /// 手動接続のための車両識別によるアダプター占有状態を切り替えます。
    ///
    /// 責務: 占有開始と終了の境界通知が重複せず対称に1回ずつ呼ばれるよう状態フラグを管理します。
    private func setConnectionIdentificationActive(_ active: Bool) {
        guard isConnectionIdentificationActive != active else { return }
        isConnectionIdentificationActive = active
        if active { connectionIdentificationWillBegin() } else { connectionIdentificationDidEnd() }
    }

    /// 保存・写真取込・削除・再読込の操作を非同期ワークフローとして開始します。
    ///
    /// 責務: 永続化や取込を伴う操作1件を、二重送信抑止と編集中保護のもとで個別管理タスクへ振り分けます。
    private func startPersistenceWorkflow(for action: VehicleManagementAction) {
        guard let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        switch action {
        case let .vehicleSaved(vehicle):
            guard !state.isPersistenceBusy else { return }
            state.isSaving = true
            state.editorFailureKey = nil
            photoImportTask?.cancel(); photoImportTask = nil
            enqueueStorageTask(for: expectedAccount, isLoad: false) { [weak self] in
                await self?.save(vehicle, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case let .photoSelected(url):
            photoImportTask?.cancel()
            photoImportTask = Task { [weak self] in
                await self?.importPhoto(at: url, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case let .vehicleDeleted(id):
            guard !state.isPersistenceBusy else { return }
            state.isDeleting = true
            enqueueStorageTask(for: expectedAccount, isLoad: false) { [weak self] in
                await self?.delete(id, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case .refreshRequested:
            loadActivitySummaries(for: expectedAccount)
            guard state.canStartRefresh else { return }
            enqueueStorageTask(for: expectedAccount, isLoad: true) { [weak self] in
                await self?.loadVehicles(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        default: break
        }
    }

    /// 同一アカウントの読込・保存・削除タスクを先行タスクのキャンセルと完了待機を伴って直列実行します。
    ///
    /// 責務: キャンセル済み同期による上書きや保存・削除の競合を防ぐため、同一アカウント内の永続化処理を直列化します。
    private func enqueueStorageTask(
        for accountIdentifier: String,
        isLoad: Bool,
        operation: @escaping @MainActor () async -> Void
    ) {
        let previousStorage = storageTasksByAccount[accountIdentifier]
        let previousUpload = uploadTasksByAccount[accountIdentifier]
        loadTask?.cancel(); persistenceTask?.cancel()
        uploadTargetsTask?.cancel(); uploadTargetsTask = nil
        previousStorage?.cancel(); previousUpload?.cancel()
        if isLoad { persistenceTask = nil } else { loadTask = nil }
        let task = Task {
            _ = await previousStorage?.value
            _ = await previousUpload?.value
            await operation()
        }
        storageTasksByAccount[accountIdentifier] = task
        if isLoad { loadTask = task } else { persistenceTask = task }
    }

    /// 新しいアカウントスコープを有効化または解除します。
    ///
    /// 責務: 認証識別子の変化時に全非同期タスク破棄・世代更新・状態初期化を行い、有効アカウントなら再読込を開始します。
    private func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        loadTask?.cancel(); loadTask = nil
        uploadTargetsTask?.cancel(); uploadTargetsTask = nil
        identificationTask?.cancel(); identificationTask = nil
        persistenceTask?.cancel(); persistenceTask = nil
        photoImportTask?.cancel(); photoImportTask = nil
        setConnectionIdentificationActive(false)
        accountIdentifier = normalized
        accountGeneration &+= 1
        state = VehicleManagementState()
        guard let normalized else { return }
        let expectedGeneration = accountGeneration
        enqueueStorageTask(for: normalized, isLoad: true) { [weak self] in
            await self?.loadVehicles(expectedAccount: normalized, expectedGeneration: expectedGeneration)
        }
    }

    /// 現在のアカウント識別子と世代番号が開始時点と一致し、未キャンセルであるかを返します。
    ///
    /// 責務: 非同期処理の前後でアカウント切替やタスク取消が発生していないかを判定します。
    private func isCurrentAccount(_ expectedAccount: String, generation expectedGeneration: UInt) -> Bool {
        !Task.isCancelled && accountGeneration == expectedGeneration && accountIdentifier == expectedAccount
    }

    /// 現在アカウントの車両一覧を同期先またはローカルから読み込みます。
    ///
    /// 責務: 一覧読込・同期結果を状態へ反映し、同期失敗時は `.idle`＋エラーキーとして Home タブ乗っ取りを防ぎます。
    private func loadVehicles(expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.phase = .loading
        let outcome = await persistenceFlow.executeLoad(for: expectedAccount, currentVehicles: state.vehicles)
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        let uploadTargets = persistenceFlow.applyLoadedOutcome(
            outcome,
            to: &state,
            specialModelCodes: { pidSettings.specialModelCodes(for: $0) }
        )
        if case .loaded = outcome { loadActivitySummaries(for: expectedAccount) }
        startUploadTargets(uploadTargets, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
    }

    /// ローカル側のみに存在する車両をバックグラウンドで同期先へ順次アップロードします。
    ///
    /// 責務: 各反復前にキャンセルとアカウント世代を確認し、切替後の残余アップロードを防ぎます。
    private func startUploadTargets(_ targets: [VehicleProfile], expectedAccount: String, expectedGeneration: UInt) {
        uploadTargetsTask?.cancel()
        guard !targets.isEmpty else { uploadTargetsTask = nil; uploadTasksByAccount[expectedAccount] = nil; return }
        let task = Task { [weak self] in
            for vehicle in targets {
                guard let self, self.isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
                try? await self.repository.saveVehicle(vehicle, for: expectedAccount)
            }
        }
        uploadTargetsTask = task
        uploadTasksByAccount[expectedAccount] = task
    }

    /// 現在アカウントの接続履歴を Garage 用の車両別集計へ読み込みます。
    ///
    /// 責務: 1件のアカウント識別子へ対応する車両別ログ集計を現在状態へ反映します。
    private func loadActivitySummaries(for accountIdentifier: String?) {
        guard let accountIdentifier, let loadVehicleActivitySummaries else { return }
        state.activityByVehicleID = (try? loadVehicleActivitySummaries.execute(accountIdentifier: accountIdentifier)) ?? [:]
    }

    /// OBD 識別結果を登録済み接続または登録確認へ反映します。
    ///
    /// 責務: 1回の HOME 接続要求を車両識別子の照合結果に応じた状態へ進めます。未登録なら確認画面へ留めて先行記録は始めません。
    private func identifyVehicle(using endpoint: OBDConnectionEndpoint, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration), state.phase != .identifying else { return }
        setConnectionIdentificationActive(true)
        state.connectionEndpoint = endpoint; state.pendingIdentification = nil
        state.editingVehicle = nil; state.editingSessionID = nil; state.registrationOrigin = nil
        state.phase = .identifying; state.failureKey = nil; state.identificationFailureStage = nil
        do {
            let result = try await identifyForConnection.execute(endpoint: endpoint, vehicles: state.vehicles)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { setConnectionIdentificationActive(false); return }
            switch result {
            case let .registered(vehicle, snapshot):
                state.connectionVehicle = vehicle; state.activeUnregisteredIdentification = nil
                state.phase = .readyToConnect
                connectionVehicleDidResolve(vehicle, endpoint, snapshot)
                setConnectionIdentificationActive(false)
                loadActivitySummaries(for: expectedAccount)
            case let .requiresRegistration(snapshot):
                state.pendingIdentification = snapshot
                state.phase = .confirmingIdentification
            }
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { setConnectionIdentificationActive(false); return }
            let failure = VehicleIdentificationFailure(error: error)
            state.phase = .failed; state.identificationFailureStage = failure.stage; state.failureKey = failure.failureKey
            setConnectionIdentificationActive(false)
        }
    }

    /// 選択画像を現在の編集プロフィールへ反映します。
    ///
    /// 責務: 1件のファイル選択結果を編集中車両の写真データへ変換し、失敗時はエディタを維持します。
    private func importPhoto(at url: URL, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration), state.editingVehicle != nil else { return }
        do {
            let photoData = try await photoImporter.importPhoto(at: url)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration),
                  var latestVehicle = state.editingVehicle else { return }
            latestVehicle.photoData = photoData
            state.editingVehicle = latestVehicle
            state.photoRevision &+= 1
            state.editorFailureKey = nil
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.editorFailureKey = "garage.error.photo"
        }
    }

    /// 1件のプロフィールをローカル保存し、成功後に接続反映とバックグラウンド同期を実行します。
    ///
    /// 責務: 保存失敗時はエディタと編集ドラフトおよびアダプター占有状態を維持して再試行可能にします。
    private func save(_ vehicle: VehicleProfile, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        let isRegistration = state.phase == .registering
        let connectionIdentification = isRegistration ? state.pendingIdentification : nil
        let origin = state.registrationOrigin
        let saved = persistenceFlow.prepareVehicleForSave(
            vehicle,
            isRegistration: isRegistration,
            activeUnregistered: state.activeUnregisteredIdentification
        )
        do {
            try await repository.saveVehicle(saved, for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            applySavedVehicle(
                saved,
                expectedAccount: expectedAccount,
                isRegistration: isRegistration,
                connectionIdentification: connectionIdentification,
                origin: origin
            )
            let syncOutcome = await persistenceFlow.executeSynchronizeAfterSave(accountIdentifier: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            persistenceFlow.applyPostSaveSyncOutcome(
                syncOutcome,
                to: &state,
                specialModelCodes: { pidSettings.specialModelCodes(for: $0) }
            )
        } catch is CancellationError {
            if accountGeneration == expectedGeneration, accountIdentifier == expectedAccount { state.isSaving = false }
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.isSaving = false; state.editorFailureKey = "garage.error.save"
        }
    }

    /// 保存に成功した車両プロフィールを状態と関連通知へ反映します。
    ///
    /// 責務: 先に `state.vehicles` を更新してから新規登録・途中登録・更新通知を発火し、参照先の整合性を保ちます。
    private func applySavedVehicle(
        _ saved: VehicleProfile,
        expectedAccount: String,
        isRegistration: Bool,
        connectionIdentification: VehicleIdentificationSnapshot?,
        origin: VehicleManagementState.RegistrationOrigin?
    ) {
        persistenceFlow.applySavedProfile(saved, to: &state, specialModelCodes: nil)
        if let codes = pidSettings.specialModelCodes(for: state.vehicles) {
            state.specialPIDModelCodeByVehicleID = codes
        }
        if isRegistration {
            let didNotifyRegistration = (try? vehicleDidRegister(saved, expectedAccount)) != nil
            if let connectionIdentification, let endpoint = state.connectionEndpoint {
                state.connectionVehicle = saved; state.connectionEndpoint = nil; state.activeUnregisteredIdentification = nil
                connectionVehicleDidResolve(saved, endpoint, connectionIdentification)
                setConnectionIdentificationActive(false)
            } else {
                persistenceFlow.applyUnregisteredRegistrationDisposition(
                    saved: saved,
                    origin: origin,
                    to: &state,
                    notify: unregisteredConnectionVehicleDidRegister
                )
            }
            state.failureKey = didNotifyRegistration ? nil : "garage.error.session_assignment"
        } else {
            if state.connectionVehicle?.id == saved.id { state.connectionVehicle = saved }
            registeredVehicleDidUpdate(saved)
            state.failureKey = nil
        }
        loadActivitySummaries(for: expectedAccount)
    }

    /// 指定車両と関連データを現在アカウントから削除します。
    ///
    /// 責務: カスケード削除および同期失敗時の GRDB 再取得結果を状態と他 Feature へ反映します。
    private func delete(_ id: VehicleID, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        defer {
            if accountGeneration == expectedGeneration, accountIdentifier == expectedAccount { state.isDeleting = false }
        }
        let outcome = await persistenceFlow.executeDelete(id, accountIdentifier: expectedAccount)
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.phase = .idle
        switch outcome {
        case .deleted:
            persistenceFlow.applyDeletedCleanup(id: id, reloadedVehicles: nil, to: &state)
            state.failureKey = nil; vehicleSessionsDidDelete(); vehicleMaintenanceDidDelete()
        case let .deletedButSyncFailed(reloadedVehicles):
            persistenceFlow.applyDeletedCleanup(id: id, reloadedVehicles: reloadedVehicles, to: &state)
            state.failureKey = "garage.error.sync"; vehicleSessionsDidDelete(); vehicleMaintenanceDidDelete()
        case .activeSession:
            state.failureKey = "garage.error.delete_active_session"
        case .failed:
            state.failureKey = "garage.error.delete"
        case .cancelled:
            return
        }
    }
}
