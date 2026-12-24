import Foundation
import ZD8Domain

/// `VehicleManagementModel` の車両識別・接続確認・登録編集遷移を担当します。
extension VehicleManagementModel {
    /// 登録・編集開始および写真削除操作を適用し、必要な進行中タスクを停止します。
    ///
    /// 責務: 写真削除時は取込タスクを停止し、編集・登録開始時は一覧読込タスクを停止して競合を防ぎます。
    func applyProfileEditingAction(_ action: VehicleManagementAction) {
        let previousEditingSessionID = state.editingSessionID
        if case .photoRemoved = action {
            photoImportTask?.cancel()
            photoImportTask = nil
        }
        profileEditing.apply(action, to: &state)
        if state.editingSessionID != previousEditingSessionID {
            cancelSpecificationLookupAndReset(resetPatch: true)
        }
        if state.isEditingOrRegistering {
            loadTask?.cancel()
            loadTask = nil
        }
    }

    /// 指定された実行主体でアダプター占有を開始します（既に占有中ならオーナーのみ更新します）。
    ///
    /// 責務: 直列化された後続タスクへシームレスに占有を引き継ぎつつ、`willBegin` 通知の重複発火を防ぎます。
    func beginAdapterOccupancy(for owner: AdapterOccupancyOwner) {
        adapterOccupancyOwner = owner
        setConnectionIdentificationActive(true)
    }

    /// 占有オーナーが指定主体と一致し、後続のアクティブタスクが存在しない場合のみアダプター占有を解放します。
    ///
    /// 責務: 通信停止・セッション終了ドレイン完了後の `defer` で呼び出し、引き継ぎ先が無いときだけ 1 回解放します。
    func releaseAdapterOccupancyIfUnused(owner: AdapterOccupancyOwner) {
        guard adapterOccupancyOwner == owner,
              identificationTask == nil,
              reprobeTask == nil else {
            return
        }
        setConnectionIdentificationActive(false)
    }

    /// 指定アクションから OBD 終端を取り出し、進行中の再プローブをドレインした上で車両識別タスクを開始します。
    ///
    /// 責務: 新規識別・再試行で有効な接続終端がある時に進行中の再プローブ停止・ドレイン完了を待ち、現在世代の識別処理を起動します。
    func startIdentification(for action: VehicleManagementAction) {
        let endpoint = if case let .identifyRequested(requested) = action { requested } else { state.connectionEndpoint }
        guard let endpoint,
              let expectedAccount = accountIdentifier,
              !state.isPersistenceBusy,
              state.phase != .identifying,
              identificationTask == nil else { return }
        loadTask?.cancel(); loadTask = nil
        let previousReprobeTask = reprobeTask
        if previousReprobeTask != nil {
            cancelPIDReprobe(clearMessages: false)
        }
        let expectedAccountGeneration = accountGeneration
        identificationGeneration &+= 1
        let expectedIdentificationGeneration = identificationGeneration
        if isConnectionIdentificationActive {
            adapterOccupancyOwner = .identification(expectedIdentificationGeneration)
        }
        identificationTask = Task { [weak self] in
            _ = await previousReprobeTask?.value
            await self?.identifyVehicle(
                using: endpoint,
                expectedAccount: expectedAccount,
                expectedGeneration: expectedAccountGeneration,
                expectedIdentificationGeneration: expectedIdentificationGeneration
            )
        }
    }

    /// 登録や編集のキャンセル操作を反映し、関連タスクと識別占有を解放します。
    ///
    /// 責務: 進行中の写真取込・保存タスクを停止し、編集状態クリアと手動アダプター占有の終了をまとめて行います。
    func cancelEditingAndIdentification(for action: VehicleManagementAction) {
        photoImportTask?.cancel()
        photoImportTask = nil
        cancelSpecificationLookupAndReset(resetPatch: true)
        persistenceTask?.cancel()
        persistenceTask = nil
        profileEditing.apply(action, to: &state)
        setConnectionIdentificationActive(false)
    }

    /// 確認待ちの未登録車両について、登録せずに未登録接続・記録を開始します。
    ///
    /// 責務: 保持中の接続終端と識別観測で未登録接続を開始し、未登録識別コンテキストへ引き継いで一時状態を片付けます。
    func confirmUnregisteredConnection() {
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
    func setConnectionIdentificationActive(_ active: Bool) {
        if !active {
            adapterOccupancyOwner = nil
        }
        guard isConnectionIdentificationActive != active else { return }
        isConnectionIdentificationActive = active
        if active { connectionIdentificationWillBegin() } else { connectionIdentificationDidEnd() }
    }

    /// OBD 識別結果を登録済み接続または登録確認へ反映します。
    ///
    /// 責務: 1回の HOME 接続要求を車両識別子の照合結果に応じた状態へ進めます。未登録なら確認画面へ留めて先行記録は始めません。
    func identifyVehicle(
        using endpoint: OBDConnectionEndpoint,
        expectedAccount: String,
        expectedGeneration: UInt,
        expectedIdentificationGeneration: UInt64
    ) async {
        defer {
            finishIdentificationTask(
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration,
                expectedIdentificationGeneration: expectedIdentificationGeneration
            )
        }
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration),
              identificationGeneration == expectedIdentificationGeneration,
              state.phase != .identifying else {
            return
        }
        beginAdapterOccupancy(for: .identification(expectedIdentificationGeneration))
        cancelSpecificationLookupAndReset(resetPatch: true)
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

    /// 車両識別タスクの終了時に参照と未解放占有を後始末します。
    ///
    /// 責務: 早期中断・キャンセル時を含め、`identificationTask` の解放と未確定時のみのアダプター占有解放を保証します。
    private func finishIdentificationTask(
        expectedAccount: String,
        expectedGeneration: UInt,
        expectedIdentificationGeneration: UInt64
    ) {
        if identificationGeneration == expectedIdentificationGeneration {
            identificationTask = nil
        }
        guard accountGeneration == expectedGeneration,
              accountIdentifier == expectedAccount else {
            return
        }
        if state.phase != .confirmingIdentification && state.phase != .registering {
            releaseAdapterOccupancyIfUnused(owner: .identification(expectedIdentificationGeneration))
        }
    }
}
