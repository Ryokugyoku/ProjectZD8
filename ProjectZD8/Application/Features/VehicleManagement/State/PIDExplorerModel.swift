import Foundation
import Observation
import ZD8Domain

/// 独自PID探索・ログHex数式ラボ・コミュニティ共有画面の状態遷移、非同期世代管理、ドラフト保護、双方向排他を制御します。
@MainActor
@Observable
final class PIDExplorerModel {
    /// Platform が描画する現在状態です。
    var state: PIDExplorerState

    @ObservationIgnored let liveDiscovery: RunPIDLiveDiscoveryUseCase
    @ObservationIgnored let manageCustomPID: ManageCustomOBDPIDUseCase
    @ObservationIgnored let submitCommunityPID: SubmitCommunityPIDUseCase?
    @ObservationIgnored let submitReliabilityReport: SubmitPIDReliabilityReportUseCase?
    @ObservationIgnored let synchronizeCommunityPID: SynchronizeCommunityPIDUseCase?
    @ObservationIgnored let sessionHexPort: (any PIDDiscoverySessionHexPort)?
    @ObservationIgnored let localeProvider: @Sendable () -> Locale
    @ObservationIgnored let canStartDiscovery: @MainActor () -> Bool
    @ObservationIgnored let requestAdapterOccupancy: @MainActor (UInt64) -> Bool
    @ObservationIgnored let releaseAdapterOccupancy: @MainActor (UInt64) -> Void

    @ObservationIgnored private var accountGeneration: UInt = 0
    @ObservationIgnored private var discoverySessionGeneration: UInt64 = 0
    @ObservationIgnored private var activeDiscoveryOccupancyGeneration: UInt64?
    @ObservationIgnored private var hexExtractionGeneration: UInt64 = 0
    @ObservationIgnored private var communitySyncGeneration: UInt64 = 0
    @ObservationIgnored private var discoveryStopTask: Task<Void, Never>?
    @ObservationIgnored private var hexExtractionTask: Task<Void, Never>?
    @ObservationIgnored private var communitySyncTask: Task<Void, Never>?
    @ObservationIgnored private var scoreLoadTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var scoreLoadTokens: [String: UUID] = [:]

    /// ライブ探索またはアダプター占有が現在アクティブかどうかを返します。
    var isPIDDiscoveryActive: Bool {
        state.isDiscoveryActive || liveDiscovery.isRunning || discoveryStopTask != nil
    }

    /// 探索・独自PID管理・コミュニティ同期の各ユースケースおよび排他ガードを接続してモデルを生成します。
    /// 責務: 状態と副作用境界（ライブ探索・Hex抽出・独自PID永続化・コミュニティ投稿/報告・排他通知）を初期化します。
    init(
        state: PIDExplorerState = PIDExplorerState(),
        liveDiscovery: RunPIDLiveDiscoveryUseCase, manageCustomPID: ManageCustomOBDPIDUseCase,
        submitCommunityPID: SubmitCommunityPIDUseCase? = nil, submitReliabilityReport: SubmitPIDReliabilityReportUseCase? = nil,
        synchronizeCommunityPID: SynchronizeCommunityPIDUseCase? = nil, sessionHexPort: (any PIDDiscoverySessionHexPort)? = nil,
        localeProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent },
        canStartDiscovery: @escaping @MainActor () -> Bool = { true },
        requestAdapterOccupancy: @escaping @MainActor (UInt64) -> Bool = { _ in true },
        releaseAdapterOccupancy: @escaping @MainActor (UInt64) -> Void = { _ in }
    ) {
        self.state = state; self.liveDiscovery = liveDiscovery; self.manageCustomPID = manageCustomPID
        self.submitCommunityPID = submitCommunityPID; self.submitReliabilityReport = submitReliabilityReport
        self.synchronizeCommunityPID = synchronizeCommunityPID; self.sessionHexPort = sessionHexPort
        self.localeProvider = localeProvider; self.canStartDiscovery = canStartDiscovery
        self.requestAdapterOccupancy = requestAdapterOccupancy; self.releaseAdapterOccupancy = releaseAdapterOccupancy
    }

    /// モデル破棄時に進行中の全非同期タスクを取り消します。
    isolated deinit {
        discoveryStopTask?.cancel(); hexExtractionTask?.cancel(); communitySyncTask?.cancel()
        scoreLoadTasks.values.forEach { $0.cancel() }
    }

    /// 画面またはルートからの型付き操作を受け付け、対応する状態更新または非同期処理へ振り分けます。
    /// 責務: 純粋状態更新は `PIDExplorerState` へ委譲し、副作用を伴う処理だけを各ハンドラへ振り分けます。
    func send(_ action: PIDExplorerAction) {
        switch action {
        case .endpointChanged, .modeChanged, .changedOnlyFilterChanged, .clearInlineMessages,
             .toggleSamplingTarget, .removeSamplingTarget, .clearSamplingTargets:
            state.applyViewOrSelectionAction(action)
        case .applySessionHexEntryToEditor, .applyCandidateToEditor, .applyExternalHexToEditor,
             .beginNewDraft, .editCustomDefinition, .updateDraft, .discardDraft:
            state.applyDraftAction(action, locale: localeProvider())
        case .presentSubmissionSheet, .dismissSubmissionSheet, .updateSubmissionSheet,
             .presentReliabilityReportSheet, .dismissReliabilityReportSheet, .updateReliabilityReportSheet:
            if let errorKey = state.applySheetAction(action) { state.inlineErrorKey = errorKey }
        case .accountIdentifierChanged, .vehicleContextChanged, .loadInitialData,
             .addSamplingTarget, .startDiscovery, .stopDiscovery, .resetDiscoveryObservations:
            handleLifecycleAndDiscoveryAction(action)
        case .extractSessionHex, .saveCustomPID, .finalizeDraft, .deleteCustomPID,
             .submitCommunityPID, .submitReliabilityReport, .refreshCommunityCatalog, .loadReliabilityScore:
            handleLabAndCommunityAction(action)
        }
    }

    /// 進行中のライブ探索を停止し、通信セッションの `endSession()` ドレイン完了まで待機します。
    /// 責務: `LiveTelemetry`・車両識別・再プローブ・アカウント削除開始前にアダプター占有を安全に解放します。
    func stopDiscoveryAndWait() async {
        let pendingStop = discoveryStopTask; discoveryStopTask = nil
        pendingStop?.cancel(); _ = await pendingStop?.value
        await drainDiscovery(persistSnapshot: false)
    }

    /// アカウント・車両切替とライブ探索制御アクションを振り分けます。
    /// 責務: 環境変更・サンプリング対象検証・探索開始/停止/リセットの各処理を起動します。
    private func handleLifecycleAndDiscoveryAction(_ action: PIDExplorerAction) {
        switch action {
        case let .accountIdentifierChanged(newAccount): switchAccount(to: newAccount)
        case let .vehicleContextChanged(vehicleID, modelCode, publicDefinitions):
            updateVehicleContext(vehicleID: vehicleID, modelCode: modelCode, publicDefinitions: publicDefinitions)
        case .loadInitialData:
            reloadLocalStatePreservingDraft(); startCommunitySync(forceRefresh: false)
        case let .addSamplingTarget(service, pid, header, responseHeader):
            let target = PIDDiscoverySamplingTarget(service: service, pid: pid, header: header, responseHeader: responseHeader)
            do {
                _ = try liveDiscovery.validateSamplingPlan(from: [target])
                state.inlineErrorKey = state.toggleSamplingTarget(target)
            } catch {
                state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.invalid_sampling_target")
            }
        case .startDiscovery: startLiveDiscovery()
        case .stopDiscovery:
            guard discoveryStopTask == nil else { return }
            let targetVehicleID = state.selectedVehicleID
            discoveryStopTask = Task { [weak self] in
                await self?.drainDiscovery(persistSnapshot: true, overrideVehicleID: .some(targetVehicleID))
            }
        case .resetDiscoveryObservations: startResetDiscovery()
        default: break
        }
    }

    /// Hex抽出・独自PID永続化・コミュニティ投稿/報告・同期アクションを振り分けます。
    /// 責務: 各ユースケース実行系ハンドラへ操作を委譲します。
    private func handleLabAndCommunityAction(_ action: PIDExplorerAction) {
        switch action {
        case let .extractSessionHex(sessionID): startHexExtraction(sessionID: sessionID)
        case .saveCustomPID, .finalizeDraft, .deleteCustomPID: handleCustomPIDPersistenceAction(action)
        case .submitCommunityPID: executeSubmitCommunityPID()
        case .submitReliabilityReport: executeSubmitReliabilityReport()
        case let .refreshCommunityCatalog(forceRefresh): startCommunitySync(forceRefresh: forceRefresh)
        case let .loadReliabilityScore(definition, forceRefresh): startScoreLoad(for: definition, forceRefresh: forceRefresh)
        default: break
        }
    }

    /// 独自PIDの保存・下書き確定・墓石削除を実行し、結果をインライン通知またはエラーへ反映します。
    /// 責務: `ManageCustomOBDPIDUseCase` 呼び出し前後の状態更新とエラー整形を一貫制御します。
    private func handleCustomPIDPersistenceAction(_ action: PIDExplorerAction) {
        guard let account = state.nonEmptyAccountIdentifier else {
            state.inlineErrorKey = "pid_explorer.error.account_required"; return
        }
        state.isSavingCustomPID = true; state.inlineErrorKey = nil; state.inlineNoticeKey = nil
        defer { state.isSavingCustomPID = false }

        do {
            switch action {
            case let .saveCustomPID(asDraft): try saveCurrentDraft(account: account, asDraft: asDraft)
            case let .finalizeDraft(id):
                let finalized = try manageCustomPID.finalizeDraft(id: id, for: account)
                if state.formulaDraft.editingCustomID == id { state.applyDraft(.fromCustomDefinition(finalized), locale: localeProvider()) }
                state.inlineNoticeKey = "pid_explorer.notice.custom_pid_saved"
            case let .deleteCustomPID(id):
                try manageCustomPID.delete(id: id, for: account)
                if state.formulaDraft.editingCustomID == id {
                    let blank = PIDExplorerState.FormulaDraft(vehicleID: state.selectedVehicleID, vehicleModelCode: state.selectedVehicleModelCode ?? "")
                    state.applyDraft(blank, locale: localeProvider())
                }
                state.inlineNoticeKey = "pid_explorer.notice.custom_pid_deleted"
            default: break
            }
            reloadLocalStatePreservingDraft()
        } catch { state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.save_failed") }
    }

    /// 現在の編集ドラフトを解析・検証した上でローカル独自PIDとして新規作成または更新保存します。
    /// 責務: ドラフト解析エラー時は保存を行わず、成功時は保存後状態へドラフトを更新します。
    private func saveCurrentDraft(account: String, asDraft: Bool) throws {
        switch state.formulaDraft.makeDraftInput(asDraftOverride: asDraft) {
        case let .failure(errorKey): state.inlineErrorKey = errorKey.rawValue
        case let .success(input):
            let saved = if let editingID = state.formulaDraft.editingCustomID {
                try manageCustomPID.update(id: editingID, accountIdentifier: account, input: input)
            } else {
                try manageCustomPID.create(accountIdentifier: account, input: input)
            }
            state.applyDraft(.fromCustomDefinition(saved), locale: localeProvider())
            state.inlineNoticeKey = asDraft ? "pid_explorer.notice.draft_saved" : "pid_explorer.notice.custom_pid_saved"
        }
    }

    /// アカウント切替・サインアウト時に進行中処理をキャンセルし、状態と占有をリセットします。
    /// 責務: 世代番号の更新・非同期タスク取消・探索ドレイン停止・新アカウント初期読込を直列保証します。
    private func switchAccount(to newAccount: String?) {
        let normalizedNew = PIDExplorerState.normalizedAccountIdentifier(newAccount)
        guard normalizedNew != state.accountIdentifier else { return }
        accountGeneration &+= 1; discoverySessionGeneration &+= 1
        hexExtractionGeneration &+= 1; communitySyncGeneration &+= 1
        hexExtractionTask?.cancel(); hexExtractionTask = nil
        communitySyncTask?.cancel(); communitySyncTask = nil
        scoreLoadTasks.values.forEach { $0.cancel() }; scoreLoadTasks.removeAll(); scoreLoadTokens.removeAll()

        let previousStop = discoveryStopTask; discoveryStopTask = nil; previousStop?.cancel()
        let occupiedGen = activeDiscoveryOccupancyGeneration; activeDiscoveryOccupancyGeneration = nil
        if isPIDDiscoveryActive || occupiedGen != nil {
            discoveryStopTask = Task { [weak self] in
                _ = await previousStop?.value
                await self?.liveDiscovery.stopWithoutPersisting()
                self?.liveDiscovery.resetBufferedObservations(clearSavedFallback: true)
                if let occupiedGen { self?.releaseAdapterOccupancy(occupiedGen) }
                self?.discoveryStopTask = nil
                self?.reloadLocalStatePreservingDraft()
            }
        } else { liveDiscovery.resetBufferedObservations(clearSavedFallback: true) }
        state.resetForAccountChange(newAccount: normalizedNew)
        guard normalizedNew != nil else { return }
        reloadLocalStatePreservingDraft(); startCommunitySync(forceRefresh: false)
    }

    /// 車両または公開マスタ変更時に状態を更新し、ドラフト保護を保って再集計します。
    /// 責務: 車両変更時は旧車両IDで停止・保存し、観測バッファをクリアして異車両混入を防ぎます。
    private func updateVehicleContext(vehicleID: VehicleID?, modelCode: String?, publicDefinitions: [OBDPIDDefinition]) {
        let previousVehicleID = state.selectedVehicleID
        let vehicleChanged = previousVehicleID != vehicleID
        state.selectedVehicleID = vehicleID; state.selectedVehicleModelCode = modelCode; state.publicDefinitions = publicDefinitions
        if !state.hasUnsavedDraft {
            state.formulaDraft.vehicleID = vehicleID
            state.formulaDraft.vehicleModelCode = state.formulaDraft.service == 0x01 ? "" : (modelCode ?? "")
            state.formulaPreview = state.formulaDraft.evaluatePreview(locale: localeProvider())
        }
        if vehicleChanged {
            hexExtractionGeneration &+= 1; hexExtractionTask?.cancel(); hexExtractionTask = nil
            state.candidates = []; state.selectedSamplingTargets = []; state.sessionHexEntries = []; state.selectedSessionID = nil
            if isPIDDiscoveryActive, discoveryStopTask == nil {
                discoveryStopTask = Task { [weak self] in
                    await self?.drainDiscovery(persistSnapshot: true, overrideVehicleID: .some(previousVehicleID), clearBufferOnComplete: true)
                }
            } else if !isPIDDiscoveryActive { liveDiscovery.resetBufferedObservations(clearSavedFallback: true) }
        }
        reloadLocalStatePreservingDraft()
    }

    /// ローカル独自PID・保存済み探索スナップショット・重複解決カタログを再読込します（ドラフト非上書き）。
    /// 責務: 失敗を空配列に潰さずエラー通知しつつ、`formulaDraft` の未保存編集内容を絶対に上書きしません。
    private func reloadLocalStatePreservingDraft() {
        guard let account = state.nonEmptyAccountIdentifier else {
            state.customDefinitions = []; state.catalogEntries = []; return
        }
        do {
            state.customDefinitions = if let vehicleID = state.selectedVehicleID {
                try manageCustomPID.activeDefinitions(for: account, vehicleID: vehicleID, includeShared: true)
            } else {
                try manageCustomPID.activeDefinitions(for: account)
            }
            if let vehicleID = state.selectedVehicleID, !isPIDDiscoveryActive {
                state.isSnapshotLoading = true; defer { state.isSnapshotLoading = false }
                state.candidates = try liveDiscovery.loadSavedCandidates(for: account, vehicleID: vehicleID, includeUnchanged: true)
            }
        } catch { state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.load_failed") }
        state.rebuildCatalog(using: synchronizeCommunityPID)
    }

    /// ライブ探索開始前のアカウント・車両・終端・選択計画・排他占有を一括検証します。
    /// 責務: 前提不備やアダプター占有競合時は開始を拒否してインラインエラーを設定します。
    private func validatedDiscoveryStartContext() -> (
        account: String, vehicleID: VehicleID, endpoint: OBDConnectionEndpoint, discoveryGen: UInt64
    )? {
        guard !isPIDDiscoveryActive else { return nil }
        guard let account = state.nonEmptyAccountIdentifier else {
            state.inlineErrorKey = "pid_explorer.error.account_required"; return nil
        }
        guard let vehicleID = state.selectedVehicleID else {
            state.inlineErrorKey = "pid_explorer.error.vehicle_required"; return nil
        }
        guard let endpoint = state.selectedEndpoint else {
            state.inlineErrorKey = "pid_explorer.error.endpoint_unavailable"; return nil
        }
        do { _ = try liveDiscovery.validateSamplingPlan(from: state.selectedSamplingTargets) } catch {
            state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.invalid_sampling_target"); return nil
        }
        discoverySessionGeneration &+= 1
        let expectedDiscoveryGen = discoverySessionGeneration
        guard canStartDiscovery(), requestAdapterOccupancy(expectedDiscoveryGen) else {
            state.inlineErrorKey = "pid_explorer.error.adapter_busy"; return nil
        }
        return (account, vehicleID, endpoint, expectedDiscoveryGen)
    }

    /// 個別選択サンプリングの連続ライブ探索を新世代で開始します。
    /// 責務: 世代一致コールバック経由でのみ候補更新・自発停止・占有解放を反映します。
    private func startLiveDiscovery() {
        guard let context = validatedDiscoveryStartContext() else { return }
        let expectedAccountGen = accountGeneration; let expectedDiscoveryGen = context.discoveryGen
        activeDiscoveryOccupancyGeneration = expectedDiscoveryGen
        state.isDiscoveryActive = true; state.inlineErrorKey = nil; state.discoveryStopNoticeKey = nil
        do {
            try liveDiscovery.start(
                targets: state.selectedSamplingTargets, using: context.endpoint,
                accountIdentifier: context.account, vehicleID: context.vehicleID, includeUnchanged: true,
                onUpdate: { [weak self] updated in
                    guard let self, self.accountGeneration == expectedAccountGen,
                          self.discoverySessionGeneration == expectedDiscoveryGen else { return }
                    self.state.candidates = updated
                },
                onStop: { [weak self] reason in
                    guard let self, self.accountGeneration == expectedAccountGen,
                          self.discoverySessionGeneration == expectedDiscoveryGen else { return }
                    self.state.isDiscoveryActive = false
                    if self.activeDiscoveryOccupancyGeneration == expectedDiscoveryGen {
                        self.activeDiscoveryOccupancyGeneration = nil; self.releaseAdapterOccupancy(expectedDiscoveryGen)
                    }
                    self.state.applyDiscoveryStopReason(reason)
                }
            )
        } catch {
            state.isDiscoveryActive = false; activeDiscoveryOccupancyGeneration = nil; releaseAdapterOccupancy(expectedDiscoveryGen)
            state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.discovery.stopped.failed")
        }
    }

    /// ライブ探索を停止し、通信ドレイン（および任意でスナップショット保存）と占有解放を完了させます。
    /// 責務: 世代を進めて古い更新を遮断し、`endSession()` 完了後に占有返却と車両切替時の再読込を行います。
    private func drainDiscovery(persistSnapshot: Bool, overrideVehicleID: VehicleID?? = nil, clearBufferOnComplete: Bool = false) async {
        discoverySessionGeneration &+= 1
        let occupiedGen = activeDiscoveryOccupancyGeneration; activeDiscoveryOccupancyGeneration = nil; state.isDiscoveryActive = false
        let targetVehicleID = overrideVehicleID ?? state.selectedVehicleID
        defer {
            if let occupiedGen { releaseAdapterOccupancy(occupiedGen) }
            discoveryStopTask = nil
            if state.selectedVehicleID != targetVehicleID {
                liveDiscovery.resetBufferedObservations(clearSavedFallback: true); reloadLocalStatePreservingDraft()
            } else if clearBufferOnComplete { liveDiscovery.resetBufferedObservations(clearSavedFallback: true) }
        }
        if persistSnapshot, let account = state.nonEmptyAccountIdentifier, let vehicleID = targetVehicleID {
            do {
                let persisted = try await liveDiscovery.stopAndPersist(accountIdentifier: account, vehicleID: vehicleID)
                if state.selectedVehicleID == vehicleID { state.candidates = persisted }
            } catch { state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.save_failed") }
        } else { await liveDiscovery.stopWithoutPersisting() }
    }

    /// 観測バッファと保存済みスナップショットを非同期で初期化します。
    /// 責務: 探索中の場合はドレイン停止してから対象車両のスナップショットを空へ置換します。
    private func startResetDiscovery() {
        guard let account = state.nonEmptyAccountIdentifier, let vehicleID = state.selectedVehicleID else {
            liveDiscovery.resetBufferedObservations(clearSavedFallback: true); state.candidates = []; return
        }
        let expectedAccountGen = accountGeneration; discoverySessionGeneration &+= 1
        let occupiedGen = activeDiscoveryOccupancyGeneration; activeDiscoveryOccupancyGeneration = nil
        state.isDiscoveryActive = false; discoveryStopTask?.cancel()
        discoveryStopTask = Task { [weak self] in
            guard let self else { return }
            defer { if let occupiedGen { self.releaseAdapterOccupancy(occupiedGen) }; self.discoveryStopTask = nil }
            do {
                try await self.liveDiscovery.clearPersistedSnapshot(for: account, vehicleID: vehicleID)
                guard self.accountGeneration == expectedAccountGen else { return }
                self.state.candidates = []; self.state.selectedSamplingTargets = []
                self.state.inlineNoticeKey = "pid_explorer.notice.discovery_reset"
            } catch {
                if self.accountGeneration == expectedAccountGen {
                    self.state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.save_failed")
                }
            }
        }
    }

    /// 過去セッションの生ログHex抽出を世代管理付きで非同期実行します。
    /// 責務: 先行抽出をキャンセルし、現在アカウント所有セッションの抽出結果のみを反映します。
    private func startHexExtraction(sessionID: ConnectionSessionID) {
        state.selectedSessionID = sessionID
        guard let account = state.nonEmptyAccountIdentifier, let sessionHexPort else {
            state.inlineErrorKey = state.nonEmptyAccountIdentifier == nil
                ? "pid_explorer.error.account_required" : "pid_explorer.error.hex_extraction_unavailable"
            return
        }
        hexExtractionTask?.cancel(); hexExtractionGeneration &+= 1
        let expectedHexGen = hexExtractionGeneration; let modelCode = state.selectedVehicleModelCode
        state.isExtractingSessionHex = true; state.inlineErrorKey = nil

        hexExtractionTask = Task { [weak self] in
            do {
                let entries = try await sessionHexPort.extractExperimentalRawHex(
                    sessionID: sessionID, accountIdentifier: account, vehicleModelCode: modelCode
                )
                guard let self, self.hexExtractionGeneration == expectedHexGen else { return }
                self.state.isExtractingSessionHex = false; self.hexExtractionTask = nil
                self.state.sessionHexEntries = entries
            } catch {
                guard let self, self.hexExtractionGeneration == expectedHexGen else { return }
                self.state.isExtractingSessionHex = false; self.hexExtractionTask = nil
                if !(error is CancellationError) {
                    self.state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.hex_extraction_failed")
                }
            }
        }
    }

    /// コミュニティ投稿リクエストを検証・アウトボックス登録し、成功時は非同期送信を起動します。
    /// 責務: 失敗時はシートを閉じずシート内 `inlineErrorKey` のみを更新してユーザー入力を保護します。
    private func executeSubmitCommunityPID() {
        guard let account = state.nonEmptyAccountIdentifier, let submitCommunityPID,
              let targetID = state.submissionSheet.targetCustomPIDID else {
            state.submissionSheet.inlineErrorKey = state.nonEmptyAccountIdentifier == nil
                ? "pid_explorer.error.account_required" : "pid_explorer.submission.error.unavailable"
            return
        }
        let sampleBytes: [UInt8]?
        switch PIDFormulaEditorPresentation.parseOptionalHexBytes(state.submissionSheet.sampleHexText) {
        case let .success(parsed): sampleBytes = parsed
        case let .failure(hexError): state.submissionSheet.inlineErrorKey = hexError.errorKey; return
        }
        state.submissionSheet.isSubmitting = true; state.submissionSheet.inlineErrorKey = nil
        defer { state.submissionSheet.isSubmitting = false }
        do {
            let request = SubmitCommunityPIDUseCase.Request(
                customPIDID: targetID, hasAcceptedLicenseAttestation: state.submissionSheet.hasAcceptedLicenseAttestation,
                sourceURI: state.submissionSheet.sourceURI, displayName: state.submissionSheet.displayName,
                notes: state.submissionSheet.notes, sampleHexPayload: sampleBytes,
                canonicalMetricKey: state.submissionSheet.canonicalMetricKey, category: state.submissionSheet.category
            )
            _ = try submitCommunityPID.submit(accountIdentifier: account, request: request)
            state.submissionSheet.isPresented = false; state.inlineNoticeKey = "pid_explorer.submission.notice.queued"
            reloadLocalStatePreservingDraft(); startCommunitySync(forceRefresh: true)
        } catch {
            state.submissionSheet.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.submission.error.failed")
        }
    }

    /// 信頼性報告リクエストを検証・アウトボックス登録し、成功時は非同期送信とスコア再集計を起動します。
    /// 責務: 失敗時はシート内 `inlineErrorKey` へ反映し、成功時は報告対象スコアの即時再評価へ繋げます。
    private func executeSubmitReliabilityReport() {
        guard let account = state.nonEmptyAccountIdentifier, let submitReliabilityReport,
              let definition = state.reliabilityReportSheet.targetDefinition else {
            state.reliabilityReportSheet.inlineErrorKey = state.nonEmptyAccountIdentifier == nil
                ? "pid_explorer.error.account_required" : "pid_explorer.report.error.unavailable"
            return
        }
        state.reliabilityReportSheet.isSubmitting = true; state.reliabilityReportSheet.inlineErrorKey = nil
        defer { state.reliabilityReportSheet.isSubmitting = false }
        do {
            let request = SubmitPIDReliabilityReportUseCase.Request(
                definition: definition, outcome: state.reliabilityReportSheet.outcome,
                hasReferenceMeterVerification: state.reliabilityReportSheet.hasReferenceMeterVerification,
                observedSampleCount: state.reliabilityReportSheet.observedSampleCount
            )
            _ = try submitReliabilityReport.submit(accountIdentifier: account, request: request)
            state.reliabilityReportSheet.isPresented = false; state.inlineNoticeKey = "pid_explorer.report.notice.queued"
            startCommunitySync(forceRefresh: true); startScoreLoad(for: definition, forceRefresh: true)
        } catch {
            state.reliabilityReportSheet.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.report.error.failed")
        }
    }

    /// アウトボックス送信およびコミュニティ投稿カタログ同期を世代管理付きで実行します。
    /// 責務: 非同期完了後も世代一致を確認し、ドラフト保護を保ってカタログ一覧を再構築します。
    private func startCommunitySync(forceRefresh: Bool) {
        guard let account = state.nonEmptyAccountIdentifier, let synchronizeCommunityPID else { return }
        communitySyncTask?.cancel(); communitySyncGeneration &+= 1
        let expectedSyncGen = communitySyncGeneration; let modelCode = state.selectedVehicleModelCode
        state.isSyncingCommunity = true

        communitySyncTask = Task { [weak self] in
            do {
                _ = try await synchronizeCommunityPID.flushOutbox(for: account)
                let loaded = try await synchronizeCommunityPID.loadSubmissions(
                    forVehicleModelCode: modelCode, accountIdentifier: account, forceRefresh: forceRefresh
                )
                guard let self, self.communitySyncGeneration == expectedSyncGen else { return }
                self.state.isSyncingCommunity = false; self.communitySyncTask = nil
                self.state.communitySubmissions = loaded; self.state.lastCommunitySyncAt = Date()
                self.reloadLocalStatePreservingDraft()
            } catch {
                guard let self, self.communitySyncGeneration == expectedSyncGen else { return }
                self.state.isSyncingCommunity = false; self.communitySyncTask = nil
                if !(error is CancellationError) {
                    self.state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.sync_failed")
                }
            }
        }
    }

    /// 指定PID定義の信頼性スコアを重複排除しつつ非同期取得します。
    /// 責務: 同一 `definitionKey` への多重取得をキャンセルし、最新トークンの評価スコアのみ反映します。
    private func startScoreLoad(for definition: OBDPIDDefinition, forceRefresh: Bool) {
        guard let account = state.nonEmptyAccountIdentifier, let synchronizeCommunityPID else { return }
        let key = definition.definitionKey; scoreLoadTasks[key]?.cancel()
        let expectedToken = UUID(); scoreLoadTokens[key] = expectedToken
        scoreLoadTasks[key] = Task { [weak self] in
            do {
                let score = try await synchronizeCommunityPID.loadReliabilityScore(
                    for: definition, accountIdentifier: account, forceRefresh: forceRefresh
                )
                guard let self, self.scoreLoadTokens[key] == expectedToken else { return }
                self.scoreLoadTasks[key] = nil; self.scoreLoadTokens[key] = nil
                self.state.reliabilityScoresByDefinitionKey[key] = score
                self.state.rebuildCatalog(using: synchronizeCommunityPID)
            } catch {
                guard let self, self.scoreLoadTokens[key] == expectedToken else { return }
                self.scoreLoadTasks[key] = nil; self.scoreLoadTokens[key] = nil
                if !(error is CancellationError) {
                    self.state.inlineErrorKey = PIDExplorerState.errorKey(for: error, fallback: "pid_explorer.error.sync_failed")
                }
            }
        }
    }
}
