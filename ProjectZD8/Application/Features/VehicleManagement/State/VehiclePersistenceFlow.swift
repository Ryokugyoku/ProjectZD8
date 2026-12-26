import Foundation
import ZD8Domain

/// 車両の同期・保存・削除・途中登録判定を担う永続化ワークフロー補助です。
@MainActor
struct VehiclePersistenceFlow {
    /// 一覧読込・同期の結果です。
    enum LoadOutcome {
        /// 同期（またはローカル読込）に成功し、車両一覧を取得しました。
        case loaded(vehicles: [VehicleProfile], uploadTargets: [VehicleProfile], syncFailed: Bool)
        /// キャンセルされたため反映を中止します。
        case cancelled
        /// 同期・ローカル読込ともに失敗しました。
        case failed
    }

    /// 保存後のバックグラウンド同期結果です。
    enum PostSaveSyncOutcome {
        /// 同期に成功し、最新の一覧を取得しました。
        case synchronized([VehicleProfile])
        /// キャンセルされました。
        case cancelled
        /// 同期に失敗しました（ローカル保存済みデータは保持されます）。
        case failed
    }

    /// 車両削除の実行結果です。
    enum DeleteOutcome {
        /// 全データの削除と同期が完了しました。
        case deleted
        /// 関連データとローカル墓石の保存は完了しましたが、CloudKit 車両同期のみ失敗しました。
        case deletedButSyncFailed(reloadedVehicles: [VehicleProfile]?)
        /// 進行中セッションがあるため削除を拒否しました。
        case activeSession
        /// 削除処理に失敗しました。
        case failed
        /// キャンセルされました。
        case cancelled
    }

    /// 未登録接続中に新規保存された車両の途中登録通知方針です。
    enum UnregisteredRegistrationDisposition: Equatable {
        /// 観測 VIN 一致ルートで既に現在セッションへ紐付いたため、追加通知は不要です。
        case observedVINMatched
        /// 非 VIN または途中登録導線のため、`unregisteredConnectionVehicleDidRegister` を発火します。
        case notifyUnregisteredConnection
        /// 進行中未登録セッションと無関係な登録のため通知しません。
        case none
    }

    /// 車両のローカル正本保存先です。
    let repository: any VehicleRepository
    /// 車両カタログの双方向同期ユースケースです。
    let synchronizeVehicles: SynchronizeVehiclesUseCase?
    /// 車両と関連セッション・整備・PID設定の削除ユースケースです。
    let deleteVehicleWithSessions: DeleteVehicleWithSessionsUseCase?
    /// 識別子正規化と照合規則です。
    private let matchingPolicy = VehicleConnectionMatchingPolicy()

    /// 保存前に VIN 正規化・未登録非 VIN 接続時の OBD 識別子引継・型式コード正規化・更新日時設定を行います。
    ///
    /// 責務: 入力値の前後空白除去と大文字正規化を行い、非 VIN 未登録接続中に VIN 空で手動追加した場合は
    /// 進行中の `obdIdentifier` を引き継ぎつつ、`modelCode`（空白正規化）および `inspectionDueDate` を欠落なく保存可能な `VehicleProfile` へ整えます。
    /// - Parameters:
    ///   - vehicle: ユーザー入力済みの車両プロフィール。
    ///   - isRegistration: 新規登録かどうか。
    ///   - activeUnregistered: 現在進行中の未登録接続識別情報。
    ///   - updatedAt: 設定する更新日時。
    /// - Returns: 保存用の `VehicleProfile`。
    func prepareVehicleForSave(
        _ vehicle: VehicleProfile,
        isRegistration: Bool,
        activeUnregistered: VehicleIdentificationSnapshot?,
        updatedAt: Date = Date()
    ) -> VehicleProfile {
        let normalizedVIN = matchingPolicy.normalizedIdentifier(vehicle.vin) ?? ""
        let normalizedOBD = matchingPolicy.normalizedIdentifier(vehicle.obdIdentifier)
        var resolvedOBD = vehicle.obdIdentifier
        if isRegistration,
           normalizedVIN.isEmpty,
           normalizedOBD == nil,
           let active = activeUnregistered,
           matchingPolicy.normalizedIdentifier(active.vin) == nil,
           let inheritedOBD = active.obdIdentifier,
           !inheritedOBD.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            resolvedOBD = inheritedOBD
        }
        return VehicleProfile(
            id: vehicle.id,
            vin: normalizedVIN,
            obdIdentifier: resolvedOBD,
            name: vehicle.name,
            manufacturer: vehicle.manufacturer,
            engineModel: vehicle.engineModel,
            powertrain: vehicle.powertrain,
            energySources: vehicle.energySources,
            tankCapacityLiters: vehicle.tankCapacityLiters,
            modelYear: vehicle.modelYear,
            note: vehicle.note,
            photoData: vehicle.photoData,
            isDefault: vehicle.isDefault,
            updatedAt: updatedAt,
            deletedAt: vehicle.deletedAt,
            analysisPreferences: vehicle.analysisPreferences,
            modelCode: matchingPolicy.normalizedModelCode(vehicle.modelCode),
            inspectionDueDate: vehicle.inspectionDueDate,
            collectsExperimentalPIDs: vehicle.collectsExperimentalPIDs
        )
    }

    /// 車両保存完了直後に 24 時間 TTL を無視した Public DB 即時同期を起動すべきかを判定します。
    ///
    /// 責務: 型式コードが解決でき、かつ新規登録・未同期・`modelCode` 変更・`modelYear` 変更のいずれかに該当する場合に `true` を返します。
    /// - Parameters:
    ///   - saved: 保存完了した最新車両プロフィール。
    ///   - previous: 保存前の既存車両プロフィール（新規登録時は `nil`）。
    ///   - isRegistration: 新規登録操作であれば `true`。
    ///   - hasExistingSyncAttempt: 解決済み型式に同期試行履歴が既にある場合は `true`。
    /// - Returns: 即時同期を起動すべきであれば `true`。
    func shouldTriggerImmediatePublicMasterSync(
        saved: VehicleProfile,
        previous: VehicleProfile?,
        isRegistration: Bool,
        hasExistingSyncAttempt: Bool
    ) -> Bool {
        guard let modelCode = matchingPolicy.vehicleModelCode(vehicle: saved) else {
            return false
        }
        if isRegistration || !hasExistingSyncAttempt {
            return true
        }
        guard let previous else { return true }
        let previousModelCode = matchingPolicy.vehicleModelCode(vehicle: previous)
        return previousModelCode != modelCode || previous.modelYear != saved.modelYear
    }

    /// 未登録接続中の新規保存に対する途中登録通知方針を判定します。
    ///
    /// 責務: 観測 VIN 一致時の重複発火と別 VIN 手動追加時の誤紐付けを防ぎつつ、非 VIN や途中登録導線で確実に通知対象を特定します。
    /// - Parameters:
    ///   - saved: 保存完了した車両プロフィール。
    ///   - active: 進行中の未登録接続識別情報。
    ///   - origin: 新規登録の開始導線。
    /// - Returns: 適用すべき途中登録通知方針。
    func unregisteredRegistrationDisposition(
        saved: VehicleProfile,
        active: VehicleIdentificationSnapshot?,
        origin: VehicleManagementState.RegistrationOrigin?
    ) -> UnregisteredRegistrationDisposition {
        guard let active else { return .none }
        let activeVIN = matchingPolicy.normalizedIdentifier(active.vin)
        let savedVIN = matchingPolicy.normalizedIdentifier(saved.vin)
        if let activeVIN {
            if savedVIN == activeVIN { return .observedVINMatched }
            return isExplicitUnregisteredOBDMatch(savedVIN: savedVIN, savedOBD: saved.obdIdentifier, active: active, origin: origin)
                ? .notifyUnregisteredConnection
                : .none
        }
        return matchesNonVINActiveSession(savedVIN: savedVIN, savedOBD: saved.obdIdentifier, active: active, origin: origin)
            ? .notifyUnregisteredConnection
            : .none
    }

    /// 観測 VIN がある未登録接続中に明示的途中登録導線から非 VIN 車両を登録したかを判定します。
    ///
    /// 責務: 観測 VIN と異なる別 VIN 手動追加を弾きつつ、OBD 識別子一致の明示的途中登録だけを許可します。
    private func isExplicitUnregisteredOBDMatch(
        savedVIN: String?,
        savedOBD: String?,
        active: VehicleIdentificationSnapshot,
        origin: VehicleManagementState.RegistrationOrigin?
    ) -> Bool {
        guard origin == .unregisteredConnection, savedVIN == nil else { return false }
        return hasMatchingOBDIdentifier(savedOBD, activeOBD: active.obdIdentifier)
    }

    /// 観測 VIN なしの未登録接続中に保存された車両が整合するかを判定します。
    ///
    /// 責務: 途中登録導線、OBD 識別子一致、または識別不能接続の VIN 空登録を途中登録対象として判定します。
    private func matchesNonVINActiveSession(
        savedVIN: String?,
        savedOBD: String?,
        active: VehicleIdentificationSnapshot,
        origin: VehicleManagementState.RegistrationOrigin?
    ) -> Bool {
        if origin == .unregisteredConnection { return true }
        guard savedVIN == nil else { return false }
        if matchingPolicy.normalizedIdentifier(active.obdIdentifier) == nil { return true }
        return hasMatchingOBDIdentifier(savedOBD, activeOBD: active.obdIdentifier)
    }

    /// 2つの OBD 由来識別子が非空かつ正規化後に一致するかを返します。
    ///
    /// 責務: 非 VIN 識別子の大文字小文字・空白差異を吸収した一致判定を提供します。
    private func hasMatchingOBDIdentifier(_ lhs: String?, activeOBD rhs: String?) -> Bool {
        guard let normalizedLHS = matchingPolicy.normalizedIdentifier(lhs),
              let normalizedRHS = matchingPolicy.normalizedIdentifier(rhs) else { return false }
        return normalizedLHS == normalizedRHS
    }

    /// 車両一覧の同期（またはローカル読込）を実行します。
    ///
    /// 責務: 双方向同期の成功時は最新一覧を返し、同期失敗時はローカル正本へフォールバックして一覧利用可否を返します。
    func executeLoad(for accountIdentifier: String, currentVehicles: [VehicleProfile]) async -> LoadOutcome {
        if let synchronizeVehicles {
            do {
                let synced = try await synchronizeVehicles.execute(accountIdentifier: accountIdentifier)
                return .loaded(vehicles: synced, uploadTargets: [], syncFailed: false)
            } catch is CancellationError {
                return .cancelled
            } catch {
                if let fallback = try? await repository.loadVehicles(for: accountIdentifier) {
                    return .loaded(vehicles: fallback, uploadTargets: [], syncFailed: true)
                }
                return .failed
            }
        }
        do {
            let remote = try await repository.loadVehicles(for: accountIdentifier)
            let syncResult = VehicleCatalogReconciliation(local: currentVehicles, remote: remote)
            return .loaded(vehicles: syncResult.merged, uploadTargets: syncResult.uploadTargets, syncFailed: false)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed
        }
    }

    /// 車両保存直後のバックグラウンド同期を実行します。
    ///
    /// 責務: ローカル保存成功後の CloudKit 反映を行い、画面の編集中・待機中段階を阻害しない結果型で返します。
    func executeSynchronizeAfterSave(accountIdentifier: String) async -> PostSaveSyncOutcome {
        guard let synchronizeVehicles else { return .cancelled }
        do {
            let synced = try await synchronizeVehicles.execute(accountIdentifier: accountIdentifier)
            return .synchronized(synced)
        } catch is CancellationError {
            return .cancelled
        } catch {
            return .failed
        }
    }

    /// 指定車両の関連データ・墓石削除・車両同期を実行します。
    ///
    /// 責務: 進行中セッション拒否と、車両同期のみ失敗時のローカル実態再取得を切り分けて返します。
    func executeDelete(_ id: VehicleID, accountIdentifier: String) async -> DeleteOutcome {
        guard let deleteVehicleWithSessions else { return .failed }
        do {
            try await deleteVehicleWithSessions.execute(vehicleID: id, accountIdentifier: accountIdentifier)
            return .deleted
        } catch is CancellationError {
            return .cancelled
        } catch DeleteVehicleWithSessionsUseCase.Error.activeSession {
            return .activeSession
        } catch DeleteVehicleWithSessionsUseCase.Error.vehicleSynchronizationFailed {
            let reloaded = try? await repository.loadVehicles(for: accountIdentifier)
            return .deletedButSyncFailed(reloadedVehicles: reloaded)
        } catch {
            return .failed
        }
    }

    /// 保存完了した車両を一覧の先頭ソート順へ反映し、編集状態を終了します。
    ///
    /// 責務: `state.vehicles` を先に更新して通知先と整合させ、編集関連の一時状態をすべて初期化します。
    func applySavedProfile(
        _ saved: VehicleProfile,
        to state: inout VehicleManagementState,
        specialModelCodes: [VehicleID: String]?
    ) {
        if let index = state.vehicles.firstIndex(where: { $0.id == saved.id }) {
            state.vehicles[index] = saved
        } else {
            state.vehicles.append(saved)
        }
        state.vehicles.sort { $0.updatedAt > $1.updatedAt }
        state.editingVehicle = nil
        state.editingSessionID = nil
        state.pendingIdentification = nil
        state.registrationOrigin = nil
        state.isSaving = false
        state.editorFailureKey = nil
        state.phase = .idle
        if let specialModelCodes {
            state.specialPIDModelCodeByVehicleID = specialModelCodes
        }
    }

    /// 車両削除完了後のメモリ状態をクリーンアップします。
    ///
    /// 責務: 一覧・活動集計・PID 設定・接続車両・編集状態を消去し、孤立した画面状態を防止します。
    func applyDeletedCleanup(
        id: VehicleID,
        reloadedVehicles: [VehicleProfile]?,
        to state: inout VehicleManagementState
    ) {
        state.vehicles = reloadedVehicles ?? state.vehicles.filter { $0.id != id }
        state.activityByVehicleID[id] = nil
        state.specialPIDModelCodeByVehicleID[id] = nil
        if state.pidSettingsVehicleID == id {
            state.pidSettingsVehicleID = nil
            state.pidSelectionItems = []
        }
        if state.connectionVehicle?.id == id {
            state.connectionVehicle = nil
        }
        state.editingVehicle = nil
        state.editingSessionID = nil
        state.registrationOrigin = nil
        state.isSaving = false
        state.editorFailureKey = nil
    }

    /// 読込結果を車両管理状態へ反映し、必要なバックグラウンドアップロード対象を返します。
    ///
    /// 責務: 同期成功・ローカルフォールバック・全体失敗を `.idle` とエラーキーへ反映し、Home タブ乗っ取りを防ぎます。
    func applyLoadedOutcome(
        _ outcome: LoadOutcome,
        to state: inout VehicleManagementState,
        specialModelCodes: ([VehicleProfile]) -> [VehicleID: String]?
    ) -> [VehicleProfile] {
        guard state.canApplyLoadedOutcome else { return [] }
        switch outcome {
        case let .loaded(vehicles, uploadTargets, syncFailed):
            state.vehicles = vehicles
            state.hasLoadedVehicles = true
            if let codes = specialModelCodes(vehicles) {
                state.specialPIDModelCodeByVehicleID = codes
            }
            state.phase = .idle
            state.failureKey = syncFailed ? "garage.error.sync" : nil
            return uploadTargets
        case .cancelled:
            return []
        case .failed:
            state.phase = .idle
            state.failureKey = "garage.error.sync"
            return []
        }
    }

    /// 保存後バックグラウンド同期の結果を車両管理状態へ反映します。
    ///
    /// 責務: 編集中状態を壊さず一覧を最新化し、同期失敗時のみエラーキーを設定します。
    func applyPostSaveSyncOutcome(
        _ outcome: PostSaveSyncOutcome,
        to state: inout VehicleManagementState,
        specialModelCodes: ([VehicleProfile]) -> [VehicleID: String]?
    ) {
        switch outcome {
        case let .synchronized(synced):
            if state.editingVehicle == nil {
                state.vehicles = synced
            }
            if let codes = specialModelCodes(state.vehicles) {
                state.specialPIDModelCodeByVehicleID = codes
            }
        case .cancelled:
            return
        case .failed:
            if state.failureKey == nil {
                state.failureKey = "garage.error.sync"
            }
        }
    }

    /// 未登録接続中の途中登録通知方針を判定し、状態更新と必要時の通知発火を行います。
    ///
    /// 責務: 観測 VIN 一致時の重複発火を抑止しつつ、非 VIN・途中登録導線で `notify` を呼び出して保持中の未登録識別を消去します。
    func applyUnregisteredRegistrationDisposition(
        saved: VehicleProfile,
        origin: VehicleManagementState.RegistrationOrigin?,
        to state: inout VehicleManagementState,
        notify: (VehicleProfile) -> Void
    ) {
        let disposition = unregisteredRegistrationDisposition(
            saved: saved,
            active: state.activeUnregisteredIdentification,
            origin: origin
        )
        if disposition == .observedVINMatched {
            state.activeUnregisteredIdentification = nil
        } else if disposition == .notifyUnregisteredConnection {
            notify(saved)
            state.activeUnregisteredIdentification = nil
        }
    }

    /// 接続セッション状態変化を未登録接続識別コンテキストと待機段階へ反映します。
    ///
    /// 責務: サインイン中のアカウントがある場合のみ、セッション終了時に未登録識別情報と `.readyToConnect` を解除します。
    func applySessionActivityChanged(
        isSessionActive: Bool,
        accountIdentifier: String?,
        to state: inout VehicleManagementState
    ) {
        guard accountIdentifier != nil, !isSessionActive else { return }
        state.activeUnregisteredIdentification = nil
        if state.phase == .readyToConnect {
            state.phase = .idle
        }
    }
}
