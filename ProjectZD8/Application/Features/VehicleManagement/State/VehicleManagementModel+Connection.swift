import Foundation
import ZD8Domain

/// `VehicleManagementModel` の車両識別・接続確認・登録編集遷移を担当します。
extension VehicleManagementModel {
    /// 登録・編集開始および写真データ反映・写真削除操作を適用し、必要な進行中タスクを停止します。
    ///
    /// 責務: 写真変更・削除時は取込タスクを停止し、編集・登録開始時は一覧読込タスクを停止して競合を防ぎます。
    func applyProfileEditingAction(_ action: VehicleManagementAction) {
        let previousEditingSessionID = state.editingSessionID
        switch action {
        case .photoRemoved, .photoDataSelected:
            photoImportTask?.cancel()
            photoImportTask = nil
        default:
            break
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

    /// 占有オーナーが指定主体と一致し、後続のアクティブタスクやライブ探索が存在しない場合のみアダプター占有を解放します。
    ///
    /// 責務: 通信停止・セッション終了ドレイン完了後の `defer` で呼び出し、識別・再プローブ・ライブ PID 探索への引き継ぎが無いときだけ 1 回解放します。
    func releaseAdapterOccupancyIfUnused(owner: AdapterOccupancyOwner) {
        guard adapterOccupancyOwner == owner,
              identificationTask == nil,
              reprobeTask == nil,
              !isPIDDiscoveryActive() else {
            return
        }
        setConnectionIdentificationActive(false)
    }

    /// 指定された実行経路にライブ PID 探索が進行中であれば停止とドレイン完了を待機します。
    ///
    /// 責務: 識別または再プローブ開始前にライブ PID 探索によるアダプター使用を確実に終了させます。
    /// - Parameter hadActiveDiscovery: 呼び出し開始時点でライブ探索が活性または占有中だったかどうか。
    func drainPIDDiscoveryIfNeeded(hadActiveDiscovery: Bool) async {
        guard hadActiveDiscovery || isPIDDiscoveryActive() else { return }
        await cancelPIDDiscoveryAndWait()
    }

    /// 指定アクションから OBD 終端を取り出し、先行タスクや再プローブ・ライブ探索をドレインした上で車両識別タスクを開始します。
    ///
    /// 責務: 新規識別・再試行で有効な接続終端がある時に同期的に待機状態へ遷移し、先行識別・再プローブ・ライブ探索の完了後に現在世代の識別処理を起動します。
    func startIdentification(for action: VehicleManagementAction) {
        guard let endpoint = requestedIdentificationEndpoint(for: action),
              let expectedAccount = accountIdentifier,
              canStartIdentification else { return }
        loadTask?.cancel(); loadTask = nil
        let previousIdentificationTask = identificationTask
        let previousReprobeTask = cancelActiveReprobeForHandover()
        let hadActiveDiscovery = isPIDDiscoveryActive() || isPIDDiscoveryOccupancyOwner
        let expectedAccountGeneration = accountGeneration
        identificationGeneration &+= 1
        activeIdentificationTaskToken &+= 1
        let expectedIdentificationGeneration = identificationGeneration
        let expectedTaskToken = activeIdentificationTaskToken
        prepareIdentifyingState(for: endpoint)
        if isConnectionIdentificationActive {
            adapterOccupancyOwner = .identification(expectedIdentificationGeneration)
        }
        identificationTask = Task { [weak self] in
            _ = await previousIdentificationTask?.value
            _ = await previousReprobeTask?.value
            await self?.drainPIDDiscoveryIfNeeded(hadActiveDiscovery: hadActiveDiscovery)
            await self?.identifyVehicle(
                using: endpoint,
                expectedAccount: expectedAccount,
                expectedGeneration: expectedAccountGeneration,
                expectedIdentificationGeneration: expectedIdentificationGeneration,
                expectedTaskToken: expectedTaskToken
            )
        }
    }

    /// 車両識別タスクを新規に開始できる前提状態かを返します。
    private var canStartIdentification: Bool {
        !state.isPersistenceBusy && state.phase != .identifying
    }

    /// 識別タスク起動前に状態を待機状態（`.identifying`）へ同期初期化します。
    ///
    /// 責務: 先行タスクのドレイン待機中でも即座に待機 UI とキャンセル操作を受け付け、連打による二重起動を抑止します。
    private func prepareIdentifyingState(for endpoint: OBDConnectionEndpoint) {
        cancelSpecificationLookupAndReset(resetPatch: true)
        state.connectionEndpoint = endpoint
        state.pendingIdentification = nil
        state.editingVehicle = nil
        state.editingSessionID = nil
        state.registrationOrigin = nil
        state.phase = .identifying
        state.failureKey = nil
        state.identificationFailureStage = nil
    }

    /// 操作種別に応じた接続対象 OBD 終端を返します。
    ///
    /// 責務: 新規識別要求時は指定終端、再試行時は保持済み終端を選択します。
    private func requestedIdentificationEndpoint(for action: VehicleManagementAction) -> OBDConnectionEndpoint? {
        if case let .identifyRequested(requested) = action { return requested }
        return state.connectionEndpoint
    }

    /// 進行中の手動 PID 再プローブがあれば停止要求を出し、ドレイン待ち用タスクを返します。
    ///
    /// 責務: 識別タスク開始前に再プローブへキャンセルを通知し、既存タスク参照を引き渡します。
    private func cancelActiveReprobeForHandover() -> Task<Void, Never>? {
        guard let previousReprobeTask = reprobeTask else { return nil }
        cancelPIDReprobe(clearMessages: false)
        return previousReprobeTask
    }

    /// 登録や編集のキャンセル操作を反映し、関連タスクと識別占有を解放します。
    ///
    /// 責務: 進行中の識別・写真取込・保存タスクを停止して状態クリアを行い、進行中識別タスクが無い場合のみ占有を同期解放します。
    func cancelEditingAndIdentification(for action: VehicleManagementAction) {
        let hadActiveIdentificationTask = (identificationTask != nil)
        identificationGeneration &+= 1
        identificationTask?.cancel()
        photoImportTask?.cancel()
        photoImportTask = nil
        cancelSpecificationLookupAndReset(resetPatch: true)
        persistenceTask?.cancel()
        persistenceTask = nil
        profileEditing.apply(action, to: &state)
        if !hadActiveIdentificationTask {
            setConnectionIdentificationActive(false)
        }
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

    /// 識別タスクが現在アカウント・現在識別世代と一致し、未キャンセルであるかを返します。
    ///
    /// 責務: 待機後や識別結果・失敗の反映前に、アカウント切替や識別キャンセルで無効化されていないかを一括判定します。
    private func isCurrentIdentificationSession(
        expectedAccount: String,
        expectedGeneration: UInt,
        expectedIdentificationGeneration: UInt64
    ) -> Bool {
        isCurrentAccount(expectedAccount, generation: expectedGeneration)
            && identificationGeneration == expectedIdentificationGeneration
    }

    /// OBD 識別結果を登録済み接続または登録確認へ反映します。
    ///
    /// 責務: 1回の HOME 接続要求を車両識別子の照合結果に応じた状態へ進めます。未登録なら確認画面へ留めて先行記録は始めません。
    func identifyVehicle(
        using endpoint: OBDConnectionEndpoint,
        expectedAccount: String,
        expectedGeneration: UInt,
        expectedIdentificationGeneration: UInt64,
        expectedTaskToken: UInt64
    ) async {
        defer {
            finishIdentificationTask(
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration,
                expectedIdentificationGeneration: expectedIdentificationGeneration,
                expectedTaskToken: expectedTaskToken
            )
        }
        guard isCurrentIdentificationSession(
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration,
            expectedIdentificationGeneration: expectedIdentificationGeneration
        ) else {
            return
        }
        beginAdapterOccupancy(for: .identification(expectedIdentificationGeneration))
        do {
            let result = try await identifyForConnection.execute(endpoint: endpoint, vehicles: state.vehicles)
            guard isCurrentIdentificationSession(
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration,
                expectedIdentificationGeneration: expectedIdentificationGeneration
            ) else {
                return
            }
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
            guard isCurrentIdentificationSession(
                expectedAccount: expectedAccount,
                expectedGeneration: expectedGeneration,
                expectedIdentificationGeneration: expectedIdentificationGeneration
            ) else {
                return
            }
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
        expectedIdentificationGeneration: UInt64,
        expectedTaskToken: UInt64
    ) {
        if activeIdentificationTaskToken == expectedTaskToken {
            identificationTask = nil
        }
        guard accountGeneration == expectedGeneration,
              accountIdentifier == expectedAccount else {
            return
        }
        let keepsIdentificationOccupancy = identificationGeneration == expectedIdentificationGeneration
            && (state.phase == .confirmingIdentification
                || (state.phase == .registering && state.registrationOrigin == .connectionIdentification))
        if !keepsIdentificationOccupancy {
            releaseAdapterOccupancyIfUnused(owner: .identification(expectedIdentificationGeneration))
        }
    }
}
