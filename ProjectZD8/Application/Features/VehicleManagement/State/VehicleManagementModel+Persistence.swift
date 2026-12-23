import Foundation
import ZD8Domain

/// `VehicleManagementModel` の永続化・同期・削除・写真取込・アカウント切替を担当します。
extension VehicleManagementModel {
    /// 保存・写真取込・削除・再読込の操作を非同期ワークフローとして開始します。
    ///
    /// 責務: 永続化や取込を伴う操作1件を、二重送信抑止と編集中保護のもとで個別管理タスクへ振り分けます。
    func startPersistenceWorkflow(for action: VehicleManagementAction) {
        guard let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        switch action {
        case let .vehicleSaved(vehicle):
            guard !state.isPersistenceBusy else { return }
            state.isSaving = true
            state.editorFailureKey = nil
            photoImportTask?.cancel(); photoImportTask = nil
            cancelSpecificationLookupTasks()
            state.specificationLookup.phase = .idle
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
    func enqueueStorageTask(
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
    func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        loadTask?.cancel(); loadTask = nil
        uploadTargetsTask?.cancel(); uploadTargetsTask = nil
        identificationTask?.cancel(); identificationTask = nil
        persistenceTask?.cancel(); persistenceTask = nil
        photoImportTask?.cancel(); photoImportTask = nil
        cancelSpecificationLookupTasks()
        analysisPreferencesTasks.values.forEach { $0.cancel() }; analysisPreferencesTasks.removeAll()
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

    /// 現在アカウントの車両一覧を同期先またはローカルから読み込みます。
    ///
    /// 責務: 一覧読込・同期結果を状態へ反映し、同期失敗時は `.idle`＋エラーキーとして Home タブ乗っ取りを防ぎます。
    func loadVehicles(expectedAccount: String, expectedGeneration: UInt) async {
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
    func startUploadTargets(_ targets: [VehicleProfile], expectedAccount: String, expectedGeneration: UInt) {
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
    func loadActivitySummaries(for accountIdentifier: String?) {
        guard let accountIdentifier, let loadVehicleActivitySummaries else { return }
        state.activityByVehicleID = (try? loadVehicleActivitySummaries.execute(accountIdentifier: accountIdentifier)) ?? [:]
    }

    /// 選択画像を現在の編集プロフィールへ反映します。
    ///
    /// 責務: 1件のファイル選択結果を編集中車両の写真データへ変換し、失敗時はエディタを維持します。
    func importPhoto(at url: URL, expectedAccount: String, expectedGeneration: UInt) async {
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
    func save(_ vehicle: VehicleProfile, expectedAccount: String, expectedGeneration: UInt) async {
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
    func applySavedVehicle(
        _ saved: VehicleProfile,
        expectedAccount: String,
        isRegistration: Bool,
        connectionIdentification: VehicleIdentificationSnapshot?,
        origin: VehicleManagementState.RegistrationOrigin?
    ) {
        persistenceFlow.applySavedProfile(saved, to: &state, specialModelCodes: nil)
        state.specificationLookup.resetSession()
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
    func delete(_ id: VehicleID, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        defer {
            if accountGeneration == expectedGeneration, accountIdentifier == expectedAccount { state.isDeleting = false }
        }
        let outcome = await persistenceFlow.executeDelete(id, accountIdentifier: expectedAccount)
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.phase = .idle
        switch outcome {
        case .deleted:
            cancelSpecificationLookupAndReset(resetPatch: true)
            persistenceFlow.applyDeletedCleanup(id: id, reloadedVehicles: nil, to: &state)
            state.failureKey = nil; vehicleSessionsDidDelete(); vehicleMaintenanceDidDelete()
        case let .deletedButSyncFailed(reloadedVehicles):
            cancelSpecificationLookupAndReset(resetPatch: true)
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
