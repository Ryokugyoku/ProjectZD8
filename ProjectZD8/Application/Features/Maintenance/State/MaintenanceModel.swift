import Foundation
import Observation
import ZD8Domain

/// 車両別整備の一覧、編集、GRDB保存、CloudKit同期を調整します。
@MainActor
@Observable
final class MaintenanceModel {
    /// Platformが描画する現在状態です。
    var state: MaintenanceState
    /// ローカル保存・削除・CloudKit 同期の実行補助です。
    @ObservationIgnored private let persistenceFlow: MaintenancePersistenceFlow
    /// ユーザー選択写真の読込境界です。
    @ObservationIgnored private let photoImporter: any MaintenancePhotoImportPort
    /// 更新日時をテスト可能に生成する処理です。
    @ObservationIgnored private let now: @Sendable () -> Date
    /// メンテナンス状況の期間・日数計算に使うカレンダーです。
    @ObservationIgnored private let calendar: Calendar
    /// 現在の整備記録を所有するAppleアカウント識別子です。
    @ObservationIgnored private var accountIdentifier: String?
    /// アカウント切替ごとに更新し、古い世代の非同期結果を破棄するための世代番号です。
    @ObservationIgnored private var accountGeneration: UInt = 0
    /// 同期タスクの世代・編集中保護・保留同期再開を司る調整役です。
    @ObservationIgnored private var syncCoordinator: MaintenanceSyncCoordinator?
    /// 整備記録の保存・削除を実行中のタスクです。
    @ObservationIgnored private var mutationTask: Task<Void, Never>?
    /// 選択写真の取込を実行中のタスクです。
    @ObservationIgnored private var photoImportTask: Task<Void, Never>?

    /// 状態と整備保存・同期境界を注入してモデルを生成します。
    ///
    /// 責務: 整備画面状態を端末内保存、遠隔同期、写真読込へ結び付けます。
    /// - Parameters:
    ///   - state: 初期表示状態。
    ///   - repository: 端末内の整備記録保存先。
    ///   - synchronize: 双方向同期ユースケース。
    ///   - photoImporter: 選択写真の読込境界。
    ///   - catalog: 部品と作業の型の定義。
    ///   - now: 作成、更新、削除日時とメンテナンス状況の基準日時の生成処理。
    ///   - calendar: メンテナンス状況の期間・日数計算に使うカレンダー。
    init(
        state: MaintenanceState,
        repository: any MaintenanceRecordRepository,
        synchronize: SynchronizeMaintenanceRecordsUseCase,
        photoImporter: any MaintenancePhotoImportPort,
        catalog: MaintenanceCatalog = MaintenanceStandardCatalog.catalog,
        now: @escaping @Sendable () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        var initialState = state
        initialState.catalog = catalog
        self.state = initialState
        let flow = MaintenancePersistenceFlow(repository: repository, synchronize: synchronize)
        persistenceFlow = flow
        self.photoImporter = photoImporter
        self.now = now
        self.calendar = calendar
        syncCoordinator = MaintenanceSyncCoordinator(
            persistenceFlow: flow,
            now: now,
            isCurrentAccount: { [weak self] account, generation in
                self?.isCurrentAccount(account, generation: generation) ?? false
            },
            matchesAccountGeneration: { [weak self] account, generation in
                guard let self else { return false }
                return accountGeneration == generation && accountIdentifier == account
            },
            readState: { [weak self] in self?.state ?? MaintenanceState() },
            updateState: { [weak self] mutate in
                guard let self else { return }
                mutate(&self.state)
                self.refreshDueStatuses()
            }
        )
        refreshDueStatuses()
    }

    /// 実行中の整備関連タスクをすべて破棄します。
    deinit {
        mutationTask?.cancel()
        photoImportTask?.cancel()
    }

    /// 1件の型付き操作を整備状態と副作用へ反映します。
    ///
    /// 責務: 操作の振り分けと、編集切替・終了後のタスク停止および保留同期再開を実行します。
    /// - Parameter action: PlatformまたはAppから通知された操作。
    func send(_ action: MaintenanceAction) {
        let wasEditing = state.draft != nil
        let previousSessionID = state.editingSessionID
        dispatchAction(action)
        handlePostActionSideEffects(action, wasEditing: wasEditing, previousSessionID: previousSessionID)
        refreshDueStatuses()
    }

    /// 操作種別に応じて副作用処理または状態遷移へ振り分けます。
    ///
    /// 責務: 副作用を伴う操作と純粋状態遷移を切り分けます。
    private func dispatchAction(_ action: MaintenanceAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case let .vehiclesChanged(vehicles): MaintenanceListTransitions.updateVehicles(vehicles, in: &state)
        case let .photoSelected(url): startPhotoImport(at: url)
        case let .photoDataAdded(data): appendPhoto(data)
        case .saveRequested: startSaveDraft()
        case .refreshRequested: syncCoordinator?.requestRefresh(account: accountIdentifier, accountGeneration: accountGeneration)
        case .confirmationAccepted: acceptConfirmation()
        default: applyTransition(action)
        }
    }

    /// 副作用のない操作を状態遷移へ振り分けます。
    ///
    /// 責務: 一覧、入力、確認の遷移を順に試し、処理した遷移で止めます。
    private func applyTransition(_ action: MaintenanceAction) {
        if MaintenanceListTransitions.apply(action, to: &state) { return }
        if MaintenanceDraftTransitions.apply(action, to: &state, now: now()) { return }
        _ = MaintenanceConfirmationTransitions.apply(action, to: &state)
    }

    /// 状態遷移後のタスク整理と保留同期再開を実行します。
    ///
    /// 責務: 編集開始時の進行中同期停止と、編集終了・確認取り下げ時の保留同期実行を保証します。
    private func handlePostActionSideEffects(
        _ action: MaintenanceAction,
        wasEditing: Bool,
        previousSessionID: UUID?
    ) {
        if state.editingSessionID != previousSessionID {
            photoImportTask?.cancel()
            photoImportTask = nil
            if state.editingSessionID != nil {
                syncCoordinator?.cancelForEditing()
            }
        }
        if state.draft == nil && wasEditing {
            syncCoordinator?.flushPendingRefreshIfNeeded(account: accountIdentifier, accountGeneration: accountGeneration)
        } else if case .confirmationDismissed = action, state.draft == nil {
            syncCoordinator?.flushPendingRefreshIfNeeded(account: accountIdentifier, accountGeneration: accountGeneration)
        }
    }

    /// メンテナンス状況を注入された時刻で計算し直します。
    ///
    /// 責務: 記録・走行距離・選択車両の変化を、保存された `dueStatuses` へ反映します。
    private func refreshDueStatuses() {
        let statuses: [MaintenanceDueStatus]
        if let vehicleID = state.selectedVehicleID {
            statuses = MaintenanceDueStatusCalculator.statuses(
                records: state.records,
                vehicleID: vehicleID,
                catalog: state.catalog,
                currentOdometer: state.odometerReadings[vehicleID],
                now: now(),
                calendar: calendar
            )
        } else {
            statuses = []
        }
        if statuses != state.dueStatuses { state.dueStatuses = statuses }
    }

    /// 認証アカウント変更時に状態を初期化してローカル読込と同期を開始します。
    ///
    /// 責務: 認証識別子の変化時のみ全タスク破棄・世代更新・全整備状態のリセットを行い、有効アカウントなら読込を開始します。
    /// - Parameter identifier: 新しいAppleアカウント識別子（空文字はサインアウト相当として扱います）。
    private func activateAccount(_ identifier: String?) {
        let normalized = identifier?.isEmpty == true ? nil : identifier
        guard normalized != accountIdentifier else { return }
        cancelAllTasks()
        accountIdentifier = normalized
        accountGeneration &+= 1
        var reset = MaintenanceState()
        reset.catalog = state.catalog
        state = reset
        refreshDueStatuses()
        guard let normalized else { return }
        syncCoordinator?.startAccountLoadAndSync(account: normalized, accountGeneration: accountGeneration)
    }

    /// 進行中のすべての整備関連非同期タスクをキャンセルして解放します。
    ///
    /// 責務: アカウント切替やサインアウト時に残存するタスク参照を一括で停止します。
    private func cancelAllTasks() {
        syncCoordinator?.resetForAccountSwitch()
        mutationTask?.cancel()
        mutationTask = nil
        photoImportTask?.cancel()
        photoImportTask = nil
    }

    /// 現在のアカウント識別子と世代番号が開始時点と一致し、未キャンセルであるかを返します。
    ///
    /// 責務: 非同期処理の前後でアカウント切替やタスク取消が発生していないかを判定します。
    private func isCurrentAccount(_ expectedAccount: String, generation expectedGeneration: UInt) -> Bool {
        !Task.isCancelled && accountGeneration == expectedGeneration && accountIdentifier == expectedAccount
    }

    /// 確認待ちの操作を実行します。
    ///
    /// 責務: 承認された破棄確認では保留遷移を実行し、削除確認では削除墓石の保存へ進めます。
    private func acceptConfirmation() {
        switch MaintenanceConfirmationTransitions.takeAccepted(from: &state) {
        case let .discardChanges(next):
            _ = MaintenanceConfirmationTransitions.applyDiscardTransition(next, to: &state, now: now())
        case let .delete(id):
            guard state.phase != .saving, let expectedAccount = accountIdentifier else { return }
            photoImportTask?.cancel()
            photoImportTask = nil
            let wasEditing = state.draft != nil
            state.phase = .saving
            if wasEditing { state.editorFailureKey = nil } else { state.failureKey = nil }
            let expectedGeneration = accountGeneration
            mutationTask?.cancel()
            mutationTask = Task { [weak self] in
                await self?.deleteRecord(
                    id: id,
                    wasEditing: wasEditing,
                    expectedAccount: expectedAccount,
                    expectedGeneration: expectedGeneration
                )
            }
        case nil: break
        }
    }

    /// 選択写真URLの読込タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 既存の写真取込をキャンセルし、現在のアカウント世代に紐づく取込タスクを起動します。
    private func startPhotoImport(at url: URL) {
        guard state.draft != nil, state.phase != .saving, let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        photoImportTask?.cancel()
        photoImportTask = Task { [weak self] in
            await self?.importPhoto(at: url, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        }
    }

    /// 編集入力の保存タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 二重送信を防ぎつつ入力を検証し、問題なければ進行中の写真取込を停止して保存状態へ遷移し、保存タスクを起動します。
    private func startSaveDraft() {
        guard state.phase != .saving,
              let draft = state.draft,
              let expectedAccount = accountIdentifier else { return }
        let issues = MaintenanceDraftValidator.issues(for: draft)
        state.draftIssues = issues
        guard issues.isEmpty else { return }
        photoImportTask?.cancel()
        photoImportTask = nil
        state.phase = .saving
        state.editorFailureKey = nil
        let expectedGeneration = accountGeneration
        mutationTask?.cancel()
        mutationTask = Task { [weak self] in
            await self?.saveDraft(draft, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        }
    }

    /// 選択写真を現在の編集入力へ追加します。
    ///
    /// 責務: 1件の選択URLを読み込み追跡可能な写真エビデンスへ変換し、失敗時はエディタ内エラーへ格納します。
    private func importPhoto(at url: URL, expectedAccount: String, expectedGeneration: UInt) async {
        guard canImportPhoto(expectedAccount: expectedAccount, generation: expectedGeneration) else { return }
        do {
            let data = try await photoImporter.importPhoto(at: url)
            guard canImportPhoto(expectedAccount: expectedAccount, generation: expectedGeneration) else { return }
            appendPhoto(data)
        } catch is CancellationError {
            return
        } catch {
            guard canImportPhoto(expectedAccount: expectedAccount, generation: expectedGeneration) else { return }
            state.editorFailureKey = "maintenance.error.photo"
        }
    }

    /// 現在の編集入力へ写真取込結果を反映できる状態かを返します。
    ///
    /// 責務: アカウント世代の一致・編集中ドラフト存在・保存中でないことをまとめて判定します。
    private func canImportPhoto(expectedAccount: String, generation expectedGeneration: UInt) -> Bool {
        isCurrentAccount(expectedAccount, generation: expectedGeneration)
            && state.draft != nil
            && state.phase != .saving
    }

    /// 読み込み済みの画像データを現在の編集入力へ追加します。
    ///
    /// 責務: 保存中でない編集状態のみを対象に、空データはエラー表示、それ以外は撮影日時つき写真として追加し、写真世代を更新します。
    /// - Parameter data: 画像データ。
    private func appendPhoto(_ data: Data) {
        guard state.draft != nil, state.phase != .saving else { return }
        guard !data.isEmpty else {
            state.editorFailureKey = "maintenance.error.photo"
            return
        }
        state.draft?.photos.append(MaintenancePhoto(data: data, capturedAt: now()))
        state.photoRevision &+= 1
        state.editorFailureKey = nil
    }

    /// 現在の編集入力を車両別Domain記録として保存します。
    ///
    /// 責務: ローカル保存成功後に編集を閉じて `syncTask` 経由で同期し、失敗時は編集中状態へ戻してエディタ内エラーを表示します。
    private func saveDraft(
        _ draft: MaintenanceEditorDraft,
        expectedAccount: String,
        expectedGeneration: UInt
    ) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        let outcome = await persistenceFlow.saveDraft(draft, for: expectedAccount, updatedAt: now())
        await applyMutationOutcome(
            outcome,
            deletedID: nil,
            wasEditing: true,
            failureKey: "maintenance.error.save",
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration
        )
    }

    /// 指定記録を削除墓石へ変換して全端末へ同期します。
    ///
    /// 責務: 1件の整備記録へ削除日時を設定してローカル保存後に `syncTask` 経由で同期し、失敗時は呼び出し元（エディタ/一覧）に応じたエラーを設定します。
    private func deleteRecord(
        id: MaintenanceRecordID,
        wasEditing: Bool,
        expectedAccount: String,
        expectedGeneration: UInt
    ) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration),
              let record = state.records.first(where: { $0.id == id }) else {
            restorePhaseAfterInterruptedMutation(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            return
        }
        let outcome = await persistenceFlow.deleteRecord(record, for: expectedAccount, deletedAt: now())
        await applyMutationOutcome(
            outcome,
            deletedID: id,
            wasEditing: wasEditing,
            failureKey: "maintenance.error.delete",
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration
        )
    }

    /// 保存または削除結果に応じて編集終了・直列同期・エラー復帰を行います。
    ///
    /// 責務: 成功時は編集を終了して `syncTask` で直列同期し、失敗時は編集側／一覧側のエラーへ振り分けます。
    private func applyMutationOutcome(
        _ outcome: MaintenancePersistenceFlow.MutationOutcome,
        deletedID: MaintenanceRecordID?,
        wasEditing: Bool,
        failureKey: String,
        expectedAccount: String,
        expectedGeneration: UInt
    ) async {
        switch outcome {
        case let .saved(localRecords, savedRecord):
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            photoImportTask?.cancel()
            photoImportTask = nil
            MaintenanceDraftTransitions.finishEditing(in: &state)
            state.records = MaintenancePersistenceFlow.resolvedRecords(
                loaded: localRecords,
                current: state.records,
                savedRecord: savedRecord
            )
            state.selectedRecordID = MaintenancePersistenceFlow.resolvedSelectedRecordID(
                current: state.selectedRecordID,
                records: state.records,
                deletedID: deletedID
            )
            refreshDueStatuses()
            await syncCoordinator?.runPostMutationSync(account: expectedAccount, accountGeneration: expectedGeneration)
        case .cancelled:
            restorePhaseAfterInterruptedMutation(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        case .failed:
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            if wasEditing || state.draft != nil {
                state.phase = .editing
                state.editorFailureKey = failureKey
            } else {
                state.phase = .failed
                state.failureKey = failureKey
            }
        }
    }

    /// 保存・削除が中断された場合に `saving` のまま取り残されないようフェーズを復帰します。
    ///
    /// 責務: アカウント一致かつ `.saving` 中のときだけ `.editing` または `.idle` へ戻します。
    private func restorePhaseAfterInterruptedMutation(expectedAccount: String, expectedGeneration: UInt) {
        guard accountGeneration == expectedGeneration,
              accountIdentifier == expectedAccount,
              state.phase == .saving else { return }
        state.phase = state.draft != nil ? .editing : .idle
    }
}
