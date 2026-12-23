import Foundation
import ZD8Domain

/// `VehicleManagementModel` の解析専用設定パッチ更新（編集ドラフト非破壊）を実装します。
extension VehicleManagementModel {
    /// セッション活動通知と解析設定パッチ更新を振り分けます。
    ///
    /// 責務: `send(_:)` の分岐複雑度・行数を抑制しつつ外部イベント・専用パッチ操作を処理します。
    func handleAuxiliaryAction(_ action: VehicleManagementAction) {
        switch action {
        case let .analysisPreferencesUpdated(vehicleID, preferences, completion):
            handleAnalysisPreferencesUpdated(vehicleID: vehicleID, preferences: preferences, completion: completion)
        case let .connectionSessionActivityChanged(isSessionActive):
            loadActivitySummaries(for: accountIdentifier)
            persistenceFlow.applySessionActivityChanged(
                isSessionActive: isSessionActive,
                accountIdentifier: accountIdentifier,
                to: &state
            )
        case let .unregisteredSessionIdentificationChanged(snapshot):
            state.activeUnregisteredIdentification = snapshot
        default:
            handleSpecificationLookupAction(action)
        }
    }

    /// アクション経由で解析専用設定のパッチ保存を起動します。
    ///
    /// 責務: `storageTasksByAccount` で直列化された更新タスクを開始し、完了結果を任意のコールバックへ通知します。
    /// - Parameters:
    ///   - vehicleID: 更新対象の車両識別子。
    ///   - preferences: 保存する解析専用設定。
    ///   - completion: 成功・失敗を受け取る任意コールバック。
    func handleAnalysisPreferencesUpdated(
        vehicleID: VehicleID,
        preferences: VehicleAnalysisPreferences,
        completion: (@MainActor (Result<VehicleProfile, any Error>) -> Void)?
    ) {
        let taskID = UUID()
        let resultTask = enqueueAnalysisPreferencesPatch(
            vehicleID: vehicleID,
            preferences: preferences,
            completion: completion
        )
        analysisPreferencesTasks[taskID] = Task { [weak self] in
            await withTaskCancellationHandler {
                _ = await resultTask.value
            } onCancel: {
                resultTask.cancel()
            }
            self?.analysisPreferencesTasks[taskID] = nil
        }
    }

    /// 解析専用設定のパッチ保存を非同期で実行し、保存済みプロフィールを返します。
    ///
    /// 責務: 保存直前に最新ローカルプロフィールを再読込し、`analysisPreferences` と `updatedAt` のみを直列保存・同期します。
    /// `state.editingVehicle`・`editingSessionID`・`phase` には一切触れず、保存失敗時は状態を先行更新しません。
    /// - Parameters:
    ///   - preferences: 保存する解析専用設定。
    ///   - vehicleID: 更新対象の車両識別子。
    /// - Returns: 保存が完了した最新の `VehicleProfile`。
    /// - Throws: アカウント不在・車両不在・保存失敗・キャンセル時のエラー。
    @discardableResult
    func updateAnalysisPreferences(
        _ preferences: VehicleAnalysisPreferences,
        for vehicleID: VehicleID
    ) async throws -> VehicleProfile {
        let taskID = UUID()
        let resultTask = enqueueAnalysisPreferencesPatch(
            vehicleID: vehicleID,
            preferences: preferences,
            completion: nil
        )
        analysisPreferencesTasks[taskID] = Task { [weak self] in
            await withTaskCancellationHandler {
                _ = await resultTask.value
            } onCancel: {
                resultTask.cancel()
            }
            self?.analysisPreferencesTasks[taskID] = nil
        }
        let result = await withTaskCancellationHandler {
            await resultTask.value
        } onCancel: {
            resultTask.cancel()
        }
        return try result.get()
    }

    /// 同一アカウントの永続化キューへパッチ保存タスクを直列連結します。
    ///
    /// 責務: 先行する保存・削除タスクの完了を待機した上でパッチ更新を実行し、`storageTasksByAccount` を更新します。
    private func enqueueAnalysisPreferencesPatch(
        vehicleID: VehicleID,
        preferences: VehicleAnalysisPreferences,
        completion: (@MainActor (Result<VehicleProfile, any Error>) -> Void)?
    ) -> Task<Result<VehicleProfile, any Error>, Never> {
        guard let expectedAccount = accountIdentifier else {
            return Task { @MainActor in
                let failure: Result<VehicleProfile, any Error> = .failure(
                    VehicleAnalysisPreferencesUpdateError.missingAccount
                )
                completion?(failure)
                return failure
            }
        }
        let expectedGeneration = accountGeneration
        let previousStorage = storageTasksByAccount[expectedAccount]
        let previousUpload = uploadTasksByAccount[expectedAccount]
        uploadTargetsTask?.cancel()
        uploadTargetsTask = nil
        previousUpload?.cancel()

        let resultTask = Task<Result<VehicleProfile, any Error>, Never> { [weak self] in
            _ = await previousStorage?.value
            _ = await previousUpload?.value
            guard let self else {
                let cancelled: Result<VehicleProfile, any Error> = .failure(CancellationError())
                completion?(cancelled)
                return cancelled
            }
            let outcome = await self.performAnalysisPreferencesPatch(
                vehicleID: vehicleID,
                preferences: preferences,
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration
            )
            completion?(outcome)
            return outcome
        }
        storageTasksByAccount[expectedAccount] = Task {
            await withTaskCancellationHandler {
                _ = await resultTask.value
            } onCancel: {
                resultTask.cancel()
            }
        }
        return resultTask
    }

    /// 最新ローカル車両の再読込・パッチ適用・保存・状態反映・CloudKit 同期を実行します。
    ///
    /// 責務: ドラフトやフェーズを破壊せずローカル永続化を確定し、保存失敗時は UI 状態を一切変更せずにエラーを返します。
    private func performAnalysisPreferencesPatch(
        vehicleID: VehicleID,
        preferences: VehicleAnalysisPreferences,
        expectedAccount: String,
        expectedGeneration: UInt
    ) async -> Result<VehicleProfile, any Error> {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else {
            return .failure(CancellationError())
        }
        do {
            let persisted = try await repository.loadVehicles(for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else {
                return .failure(CancellationError())
            }
            guard var target = persisted.first(where: { $0.id == vehicleID && $0.deletedAt == nil }) else {
                return .failure(VehicleAnalysisPreferencesUpdateError.vehicleNotFound)
            }
            target.analysisPreferences = preferences
            target.updatedAt = max(Date(), target.updatedAt)

            try await repository.saveVehicle(target, for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else {
                return .failure(CancellationError())
            }
            applyPatchedVehicleLocally(target)
            let syncOutcome = await persistenceFlow.executeSynchronizeAfterSave(accountIdentifier: expectedAccount)
            if isCurrentAccount(expectedAccount, generation: expectedGeneration) {
                persistenceFlow.applyPostSaveSyncOutcome(
                    syncOutcome,
                    to: &state,
                    specialModelCodes: { pidSettings.specialModelCodes(for: $0) }
                )
            }
            return .success(target)
        } catch {
            return .failure(error)
        }
    }

    /// ローカル保存成功後の車両一覧だけを更新し、編集中ドラフトや段階は維持します。
    ///
    /// 責務: `state.vehicles` と該当接続車両を更新し、`editingVehicle`・`editingSessionID`・`phase` には触れません。
    private func applyPatchedVehicleLocally(_ patched: VehicleProfile) {
        if let index = state.vehicles.firstIndex(where: { $0.id == patched.id }) {
            state.vehicles[index] = patched
        } else {
            state.vehicles.append(patched)
        }
        state.vehicles.sort { $0.updatedAt > $1.updatedAt }
        if state.connectionVehicle?.id == patched.id {
            state.connectionVehicle = patched
        }
    }
}
