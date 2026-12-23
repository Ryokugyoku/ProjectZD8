import Foundation
import ZD8Domain

/// `VehicleManagementModel` の既存車両への保留中 OBD 識別子マージ処理を担当します。
extension VehicleManagementModel {
    /// 確認待ちの OBD 識別情報を既存の未紐づけ車両へ紐づける非同期保存を開始します。
    ///
    /// 責務: `isPersistenceBusy` による二重実行ガードの上で、`storageTasksByAccount` キューへ直列投入します。
    /// - Parameter targetID: 紐づけ先の既存車両 ID。
    func startPendingIdentificationMerge(into targetID: VehicleID) {
        guard let expectedAccount = accountIdentifier,
              !state.isPersistenceBusy,
              state.phase == .confirmingIdentification,
              state.pendingIdentification != nil,
              state.connectionEndpoint != nil else { return }
        state.isSaving = true
        state.failureKey = nil
        photoImportTask?.cancel()
        photoImportTask = nil
        let expectedGeneration = accountGeneration
        enqueueStorageTask(for: expectedAccount, isLoad: false) { [weak self] in
            await self?.performPendingIdentificationMerge(
                into: targetID,
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration
            )
        }
    }

    /// 既存車両への OBD 識別子マージを衝突検証・ローカル保存・通知・事後同期の順で実行します。
    ///
    /// 責務: 保存確定前に `state.vehicles` / `state.phase` を書き換えず、失敗時は `.confirmingIdentification` と
    /// アダプター占有状態を維持して再試行可能にします。
    private func performPendingIdentificationMerge(
        into targetID: VehicleID,
        expectedAccount: String,
        expectedGeneration: UInt
    ) async {
        guard let context = activeMergeContext(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration) else {
            return
        }
        do {
            let updated = try VehicleProfileMergeFlow().mergePendingIdentification(
                context.snapshot,
                into: targetID,
                in: state.vehicles
            )
            try await repository.saveVehicle(updated, for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            applyMergedVehicle(
                updated,
                snapshot: context.snapshot,
                endpoint: context.endpoint,
                expectedAccount: expectedAccount
            )
            let syncOutcome = await persistenceFlow.executeSynchronizeAfterSave(accountIdentifier: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            persistenceFlow.applyPostSaveSyncOutcome(
                syncOutcome,
                to: &state,
                specialModelCodes: { pidSettings.specialModelCodes(for: $0) }
            )
        } catch {
            handlePendingIdentificationMergeFailure(
                error,
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration
            )
        }
    }

    /// マージ実行直前のアカウント整合と確認待ち識別コンテキストを取り出します。
    ///
    /// 責務: アカウント切替済みなら何もせず中断し、状態遷移済みなら `isSaving` を解除して `nil` を返します。
    private func activeMergeContext(
        expectedAccount: String,
        expectedGeneration: UInt
    ) -> (snapshot: VehicleIdentificationSnapshot, endpoint: OBDConnectionEndpoint)? {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return nil }
        guard state.phase == .confirmingIdentification,
              let snapshot = state.pendingIdentification,
              let endpoint = state.connectionEndpoint else {
            state.isSaving = false
            return nil
        }
        return (snapshot, endpoint)
    }

    /// マージ失敗またはキャンセル時に、確認待ち状態とアダプター占有を保ったまま失敗表示だけを反映します。
    ///
    /// 責務: `CancellationError` では保存中フラグのみ解除し、競合・保存失敗では `failureKey` を設定して再試行可能にします。
    private func handlePendingIdentificationMergeFailure(
        _ error: any Error,
        expectedAccount: String,
        expectedGeneration: UInt
    ) {
        if error is CancellationError {
            if accountGeneration == expectedGeneration, accountIdentifier == expectedAccount {
                state.isSaving = false
            }
            return
        }
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.isSaving = false
        if error is VehicleProfileMergeFlow.MergeError || error is VehicleProfileIdentifierLinkingError {
            state.failureKey = "garage.error.identifier_link"
        } else {
            state.failureKey = "garage.error.save"
        }
    }

    /// 永続化確定後の車両一覧・PID型式・接続解決通知・アダプター占有解除を反映します。
    ///
    /// 責務: 観測 VIN あり時は未割当セッション紐付けを実行し、`.confirmingIdentification` 経由のため
    /// `connectionVehicleDidResolve` のみを発火します（`registeredVehicleDidUpdate` の二重発火を防止）。
    private func applyMergedVehicle(
        _ updated: VehicleProfile,
        snapshot: VehicleIdentificationSnapshot,
        endpoint: OBDConnectionEndpoint,
        expectedAccount: String
    ) {
        if let index = state.vehicles.firstIndex(where: { $0.id == updated.id }) {
            state.vehicles[index] = updated
        } else {
            state.vehicles.append(updated)
        }
        state.vehicles.sort { $0.updatedAt > $1.updatedAt }
        if let codes = pidSettings.specialModelCodes(for: state.vehicles) {
            state.specialPIDModelCodeByVehicleID = codes
        }
        state.connectionVehicle = updated
        state.pendingIdentification = nil
        state.connectionEndpoint = nil
        state.activeUnregisteredIdentification = nil
        state.isSaving = false
        state.editorFailureKey = nil
        state.phase = .readyToConnect

        let hasObservedVIN = VehicleConnectionMatchingPolicy().normalizedIdentifier(snapshot.vin) != nil
        if hasObservedVIN {
            let didNotify = (try? vehicleDidRegister(updated, expectedAccount)) != nil
            state.failureKey = didNotify ? nil : "garage.error.session_assignment"
        } else {
            state.failureKey = nil
        }
        connectionVehicleDidResolve(updated, endpoint, snapshot)
        setConnectionIdentificationActive(false)
        loadActivitySummaries(for: expectedAccount)
    }
}
