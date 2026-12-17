import Foundation
import Observation

/// 車両一覧、OBD識別確認、登録編集を永続化とOBD識別へ結び付けます。
@MainActor
@Observable
final class VehicleManagementModel {
    /// Platformが描画する現在状態です。
    var state: VehicleManagementState
    /// 車両の読込、保存、削除を行う永続化境界です。
    @ObservationIgnored private let repository: any VehicleRepository
    /// 接続操作を同種の車両識別子照合へ変換するユースケースです。
    @ObservationIgnored private let identifyForConnection: IdentifyVehicleForConnectionUseCase
    /// ユーザーが選択した画像を読み込む境界です。
    @ObservationIgnored private let photoImporter: any VehiclePhotoImportPort
    /// 車両別対応PID収集設定と車種専用PID登録状態を状態へ反映する処理です。
    @ObservationIgnored private let pidSettings: VehiclePIDSettingsFlow
    /// 新規登録・編集の入力開始と終了を状態へ反映する処理です。
    @ObservationIgnored private let profileEditing = VehicleProfileEditingFlow()
    /// 接続履歴を車両別の軽量集計へ変換するユースケースです。
    @ObservationIgnored private let loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase?
    /// 車両と関連セッションを全端末から削除するユースケースです。
    @ObservationIgnored private let deleteVehicleWithSessions: DeleteVehicleWithSessionsUseCase?
    /// 車両関連セッション削除後に履歴表示へ再読込を通知する処理です。
    @ObservationIgnored private let vehicleSessionsDidDelete: @MainActor () -> Void
    /// 接続対象車両、終端、編集前のOBD識別観測をLoggingと監視開始へ通知する処理です。
    @ObservationIgnored private let connectionVehicleDidResolve: @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void
    /// 新規登録した車両をアカウントと共に通知し、観測VINが一致する未割当セッションへ紐付ける処理です。
    @ObservationIgnored private let vehicleDidRegister: @MainActor (VehicleProfile, String) throws -> Void
    /// 接続のための車両識別がアダプターへ接続し始めることを通知する処理です。
    @ObservationIgnored private let connectionIdentificationWillBegin: @MainActor () -> Void
    /// 接続のための車両識別が終わったこと(成功・失敗・登録確認待ちのすべて)を通知する処理です。
    @ObservationIgnored private let connectionIdentificationDidEnd: @MainActor () -> Void
    /// 識別した車両が未登録のとき、車両なしで接続を始めるよう通知する処理です。
    @ObservationIgnored private let unregisteredConnectionDidStart: @MainActor (OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void
    /// 現在の車両を所有するAppleアカウント識別子です。
    @ObservationIgnored private var accountIdentifier: String?
    /// アカウント切替ごとに更新し、古い世代の非同期結果を破棄するための世代番号です。
    @ObservationIgnored private var accountGeneration: UInt = 0
    /// 車両一覧の読込・再読込を実行中のタスクです。
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// ローカル補完車両のバックグラウンド保存を実行中のタスクです。
    @ObservationIgnored private var uploadTargetsTask: Task<Void, Never>?
    /// OBD接続時の車両識別を実行中のタスクです。
    @ObservationIgnored private var identificationTask: Task<Void, Never>?
    /// 車両保存・削除の永続化を実行中のタスクです。
    @ObservationIgnored private var persistenceTask: Task<Void, Never>?
    /// 選択画像ファイルの取込を実行中のタスクです。
    @ObservationIgnored private var photoImportTask: Task<Void, Never>?
    /// 手動接続のための車両識別によるアダプター占有を通知中かどうかを示します。
    @ObservationIgnored private var isConnectionIdentificationActive = false

    /// 初期状態、注入済み境界、車両確定通知先を使ってモデルを生成します。
    ///
    /// 責務: 車両管理状態を永続化、OBD識別、画像取込の各境界へ結び付けます。
    /// - Parameters:
    ///   - state: 初期表示状態。
    ///   - repository: アカウントスコープ付き車両保存先。
    ///   - identifyForConnection: VINまたは非VIN識別子の取得と登録照合を行うユースケース。
    ///   - photoImporter: 選択画像をプロフィールデータへ変換する境界。
    ///   - pidCapabilityRepository: 車両別対応PID設定の保存先。
    ///   - pidDefinitionRepository: PID名称を解決するカタログ境界。
    ///   - loadVehicleActivitySummaries: 接続履歴をGarage表示用集計へ変換するユースケース。
    ///   - deleteVehicleWithSessions: 車両と関連セッションを全端末から削除するユースケース。
    ///   - vehicleSessionsDidDelete: 車両関連セッション削除後に履歴表示へ再読込を通知する処理。
    ///   - connectionVehicleDidResolve: 接続対象車両、終端、編集前のOBD識別観測を通知する処理。
    ///   - unregisteredConnectionDidStart: 識別した車両が未登録のとき、車両なしの接続開始を通知する処理。
    ///   - unregisteredConnectionVehicleDidRegister: 呼び出し元互換のために残している未登録接続中登録通知(未登録接続後は `vehicleDidRegister` 経路を使用)。
    ///   - vehicleDidRegister: 新規登録の保存成功後に車両とアカウント識別子を受け取る処理。throw すると保存は成功のまま
    ///     `garage.error.session_assignment` を表示します。
    ///   - connectionIdentificationWillBegin: 接続のための車両識別を始める直前に呼ぶ処理。
    ///   - connectionIdentificationDidEnd: 接続のための車両識別が終わった時に必ず1回呼ぶ処理(車両・未登録の通知の後)。
    init(
        state: VehicleManagementState,
        repository: any VehicleRepository,
        identifyForConnection: IdentifyVehicleForConnectionUseCase,
        photoImporter: any VehiclePhotoImportPort,
        pidCapabilityRepository: (any VehiclePIDCapabilityRepository)? = nil,
        pidDefinitionRepository: (any OBDPIDDefinitionRepository)? = nil,
        loadVehicleActivitySummaries: LoadVehicleActivitySummariesUseCase? = nil,
        deleteVehicleWithSessions: DeleteVehicleWithSessionsUseCase? = nil,
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void = {},
        connectionVehicleDidResolve: @escaping @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _, _ in },
        unregisteredConnectionDidStart: @escaping @MainActor (OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void = { _, _ in },
        unregisteredConnectionVehicleDidRegister _: @escaping @MainActor (VehicleProfile) -> Void = { _ in },
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void = { _, _ in },
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void = {},
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void = {}
    ) {
        self.state = state
        self.repository = repository
        self.identifyForConnection = identifyForConnection
        self.photoImporter = photoImporter
        self.pidSettings = VehiclePIDSettingsFlow(pidCapabilityRepository: pidCapabilityRepository, pidDefinitionRepository: pidDefinitionRepository)
        self.loadVehicleActivitySummaries = loadVehicleActivitySummaries
        self.deleteVehicleWithSessions = deleteVehicleWithSessions
        self.vehicleSessionsDidDelete = vehicleSessionsDidDelete
        self.connectionVehicleDidResolve = connectionVehicleDidResolve
        self.vehicleDidRegister = vehicleDidRegister
        self.connectionIdentificationWillBegin = connectionIdentificationWillBegin
        self.connectionIdentificationDidEnd = connectionIdentificationDidEnd
        self.unregisteredConnectionDidStart = unregisteredConnectionDidStart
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
    /// 責務: 車両管理操作を、識別・登録編集・PID設定・非同期の永続化ワークフローのいずれか1件へ振り分けます。
    /// - Parameter action: PlatformまたはAppから通知された操作。
    func send(_ action: VehicleManagementAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case let .identifyRequested(endpoint): startIdentification(using: endpoint)
        case .identificationRetryRequested: startIdentification(using: state.connectionEndpoint)
        case .identificationConfirmed, .observedVINRegistrationRequested, .editRequested:
            profileEditing.apply(action, to: &state)
        case .unregisteredConnectionConfirmed:
            confirmUnregisteredConnection()
        case .registrationCancelled, .editCancelled:
            cancelEditingAndIdentification(for: action)
        case .pidSettingsRequested, .pidCollectionChanged, .pidSettingsClosed:
            pidSettings.apply(action, to: &state)
        case .vehicleSaved, .photoSelected, .vehicleDeleted, .refreshRequested:
            startPersistenceWorkflow(for: action)
        case let .connectionSessionActivityChanged(isSessionActive):
            applyConnectionSessionActivity(isSessionActive: isSessionActive)
        }
    }

    /// 接続セッションの開始・続行・終了を、車両別の活動の集計と接続待ちの段階へ反映します。
    ///
    /// 責務: 活動の集計を読み直し、セッションが無くなった時だけ接続待ち(`.readyToConnect`)を操作待ちへ戻します。
    /// セッションがある時と、接続待ち以外の段階は変えません(識別の途中で届いても順序に依存させないため)。
    /// アカウントが無い時は何もしません。
    /// - Parameter isSessionActive: 通知の時点で現在の接続セッションがあるかどうか。
    private func applyConnectionSessionActivity(isSessionActive: Bool) {
        guard let accountIdentifier else { return }
        loadActivitySummaries(for: accountIdentifier)
        guard !isSessionActive, state.phase == .readyToConnect else { return }
        state.phase = .idle
    }

    /// 指定OBD終端での車両識別タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 有効な接続終端がある時に既存の識別タスクを取り消し、現在のアカウント世代に紐づく識別処理を起動します。
    private func startIdentification(using endpoint: OBDConnectionEndpoint?) {
        guard let endpoint, let expectedAccount = accountIdentifier, state.phase != .identifying else { return }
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
    /// 責務: 保持中の接続終端と識別観測で未登録接続を開始し、識別占有と一時状態を片付けます。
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
        if active {
            connectionIdentificationWillBegin()
        } else {
            connectionIdentificationDidEnd()
        }
    }

    /// 保存・写真取込・削除・再読込の操作を非同期ワークフローとして開始します。
    ///
    /// 責務: 永続化や取込を伴う操作1件を、対応する個別管理タスク1件へ振り分けます。それ以外の操作は無視します。
    private func startPersistenceWorkflow(for action: VehicleManagementAction) {
        guard let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        switch action {
        case let .vehicleSaved(vehicle):
            photoImportTask?.cancel()
            photoImportTask = nil
            persistenceTask?.cancel()
            persistenceTask = Task { [weak self] in
                await self?.save(vehicle, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case let .photoSelected(url):
            photoImportTask?.cancel()
            photoImportTask = Task { [weak self] in
                await self?.importPhoto(at: url, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case let .vehicleDeleted(id):
            persistenceTask?.cancel()
            persistenceTask = Task { [weak self] in
                await self?.delete(id, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case .refreshRequested:
            loadActivitySummaries(for: expectedAccount)
            guard state.phase == .idle else { return }
            loadTask?.cancel()
            loadTask = Task { [weak self] in
                await self?.loadVehicles(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        default: break
        }
    }

    /// 新しいアカウントスコープを有効化または解除します。
    ///
    /// 責務: 認証識別子の変化時に全非同期タスク破棄・世代更新・状態初期化を行い、有効アカウントなら再読込を開始します。
    private func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        cancelAllTasks()
        setConnectionIdentificationActive(false)
        accountIdentifier = normalized
        accountGeneration &+= 1
        state = VehicleManagementState()
        guard let normalized else { return }
        let expectedGeneration = accountGeneration
        loadTask = Task { [weak self] in await self?.loadVehicles(expectedAccount: normalized, expectedGeneration: expectedGeneration) }
    }

    /// 進行中のすべての車両管理非同期タスクをキャンセルして解放します。
    ///
    /// 責務: アカウント切替やサインアウト時に残存するタスク参照を一括で安全に停止します。
    private func cancelAllTasks() {
        loadTask?.cancel()
        loadTask = nil
        uploadTargetsTask?.cancel()
        uploadTargetsTask = nil
        identificationTask?.cancel()
        identificationTask = nil
        persistenceTask?.cancel()
        persistenceTask = nil
        photoImportTask?.cancel()
        photoImportTask = nil
    }

    /// 現在のアカウント識別子と世代番号が開始時点と一致し、未キャンセルであるかを返します。
    ///
    /// 責務: 非同期処理の前後でアカウント切替やタスク取消が発生していないかを判定します。
    private func isCurrentAccount(_ expectedAccount: String, generation expectedGeneration: UInt) -> Bool {
        !Task.isCancelled && accountGeneration == expectedGeneration && accountIdentifier == expectedAccount
    }

    /// 現在アカウントの車両一覧を同期先またはキャッシュから読み込みます。
    ///
    /// 責務: 現在の1件のアカウントスコープへ車両一覧読込結果を反映し、更新日時ベースで同期待ち合わせします。
    private func loadVehicles(expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.phase = .loading
        do {
            let remote = try await repository.loadVehicles(for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            let syncResult = VehicleCatalogReconciliation(local: state.vehicles, remote: remote)
            state.vehicles = syncResult.merged
            state.hasLoadedVehicles = true
            loadActivitySummaries(for: expectedAccount)
            if let registrations = pidSettings.specialModelCodes(for: state.vehicles) {
                state.specialPIDModelCodeByVehicleID = registrations
            }
            state.phase = .idle
            state.failureKey = nil
            startUploadTargets(syncResult.uploadTargets, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.phase = .failed
            state.failureKey = "garage.error.sync"
        }
    }

    /// ローカル側のみに存在する車両をバックグラウンドで同期先へ順次アップロードします。
    ///
    /// 責務: 各反復前にキャンセルとアカウント世代を確認し、切替後の残余アップロードを防ぎます。
    private func startUploadTargets(_ targets: [VehicleProfile], expectedAccount: String, expectedGeneration: UInt) {
        uploadTargetsTask?.cancel()
        guard !targets.isEmpty else {
            uploadTargetsTask = nil
            return
        }
        uploadTargetsTask = Task { [weak self] in
            for vehicle in targets {
                guard let self, self.isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
                try? await self.repository.saveVehicle(vehicle, for: expectedAccount)
            }
        }
    }

    /// 現在アカウントの接続履歴をGarage用の車両別集計へ読み込みます。
    ///
    /// 責務: 1件のアカウント識別子へ対応する車両別ログ集計を現在状態へ反映します。
    private func loadActivitySummaries(for accountIdentifier: String) {
        guard let loadVehicleActivitySummaries else { return }
        state.activityByVehicleID = (try? loadVehicleActivitySummaries.execute(accountIdentifier: accountIdentifier)) ?? [:]
    }

    /// OBD識別結果を登録済み接続または登録確認へ反映します。
    ///
    /// 責務: 1回のHOME接続要求を車両識別子の照合結果に応じた状態へ進めます。未登録なら確認画面へ留めて先行記録は始めません。
    private func identifyVehicle(using endpoint: OBDConnectionEndpoint, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration), state.phase != .identifying else { return }
        setConnectionIdentificationActive(true)
        state.connectionEndpoint = endpoint
        state.pendingIdentification = nil
        state.editingVehicle = nil
        state.phase = .identifying
        state.failureKey = nil
        state.identificationFailureStage = nil
        do {
            let result = try await identifyForConnection.execute(endpoint: endpoint, vehicles: state.vehicles)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { setConnectionIdentificationActive(false); return }
            switch result {
            case let .registered(vehicle, snapshot):
                state.connectionVehicle = vehicle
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
            state.phase = .failed
            state.identificationFailureStage = failure.stage
            state.failureKey = failure.failureKey
            setConnectionIdentificationActive(false)
        }
    }

    /// 選択画像を現在の編集プロフィールへ反映します。
    ///
    /// 責務: 1件のファイル選択結果を編集中車両の写真データへ変換します。
    private func importPhoto(at url: URL, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration), var vehicle = state.editingVehicle else { return }
        do {
            let photoData = try await photoImporter.importPhoto(at: url)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            vehicle.photoData = photoData
            state.editingVehicle = vehicle
            state.failureKey = nil
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.failureKey = "garage.error.photo"
        }
    }

    /// 1件のプロフィールを現在アカウントへ保存します。
    ///
    /// 責務: 編集済み車両1件を保存し最新一覧へ置き換えます。接続時の識別から登録した場合は、登録車両を現在接続へ通知します。
    private func save(_ vehicle: VehicleProfile, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        let isRegistration = state.phase == .registering
        let connectionIdentification = isRegistration ? state.pendingIdentification : nil
        var saved = vehicle
        saved.updatedAt = Date()
        do {
            try await repository.saveVehicle(saved, for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            applySavedVehicle(saved, expectedAccount: expectedAccount, isRegistration: isRegistration, connectionIdentification: connectionIdentification)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            let reloaded = try? await repository.loadVehicles(for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.vehicles = reloaded ?? state.vehicles
            state.phase = .failed
            state.failureKey = "garage.error.save"
            setConnectionIdentificationActive(false)
        }
    }

    /// 保存に成功した車両プロフィールを状態と関連通知へ反映します。
    ///
    /// 責務: 一覧更新・編集状態終了・新規登録通知の結果に応じたエラーキー設定と確認由来登録後の即時接続を行います。
    private func applySavedVehicle(
        _ saved: VehicleProfile,
        expectedAccount: String,
        isRegistration: Bool,
        connectionIdentification: VehicleIdentificationSnapshot?
    ) {
        // 新規登録の通知先が throw しても保存は成功のまま扱い、紐付け失敗の文言だけを出す。
        let didNotifyRegistration = !isRegistration || (try? vehicleDidRegister(saved, expectedAccount)) != nil
        if let index = state.vehicles.firstIndex(where: { $0.id == saved.id }) {
            state.vehicles[index] = saved
        } else {
            state.vehicles.append(saved)
        }
        state.vehicles.sort { $0.updatedAt > $1.updatedAt }
        state.editingVehicle = nil
        state.pendingIdentification = nil
        if isRegistration, let connectionIdentification, let endpoint = state.connectionEndpoint {
            // 識別確認待ちから直接登録された場合のみ `pendingIdentification` と `connectionEndpoint` の両方が残る。
            // 未登録接続確定後は双方クリア済みであり、後続の観測VIN登録は上の `vehicleDidRegister` 経路で紐付ける。
            state.connectionVehicle = saved
            state.connectionEndpoint = nil
            connectionVehicleDidResolve(saved, endpoint, connectionIdentification)
            setConnectionIdentificationActive(false)
        }
        loadActivitySummaries(for: expectedAccount)
        state.phase = .idle
        state.failureKey = didNotifyRegistration ? nil : "garage.error.session_assignment"
    }

    /// 指定車両と関連セッションを現在アカウントから削除します。
    ///
    /// 責務: 指定IDの車両1件と全関連セッションを削除して表示一覧へ成功結果を反映します。
    private func delete(_ id: VehicleID, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        guard let deleteVehicleWithSessions else {
            state.phase = .failed
            state.failureKey = "garage.error.delete"
            return
        }
        do {
            try await deleteVehicleWithSessions.execute(vehicleID: id, accountIdentifier: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.vehicles.removeAll { $0.id == id }
            state.activityByVehicleID[id] = nil
            state.editingVehicle = nil
            state.phase = .idle
            state.failureKey = nil
            vehicleSessionsDidDelete()
        } catch is CancellationError {
            return
        } catch DeleteVehicleWithSessionsUseCase.Error.activeSession {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.phase = .failed
            state.failureKey = "garage.error.delete_active_session"
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.phase = .failed
            state.failureKey = "garage.error.delete"
        }
    }
}
