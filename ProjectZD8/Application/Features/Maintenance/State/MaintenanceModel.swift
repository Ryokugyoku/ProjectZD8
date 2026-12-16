import Foundation
import Observation

/// 車両別整備の一覧、編集、GRDB保存、CloudKit同期を調整します。
@MainActor
@Observable
final class MaintenanceModel {
    /// Platformが描画する現在状態です。
    var state: MaintenanceState
    /// 端末内の整備記録保存先です。
    @ObservationIgnored private let repository: any MaintenanceRecordRepository
    /// GRDBとCloudKitを双方向統合するユースケースです。
    @ObservationIgnored private let synchronize: SynchronizeMaintenanceRecordsUseCase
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
    /// ローカル読込・CloudKit同期を実行中のタスクです。
    @ObservationIgnored private var syncTask: Task<Void, Never>?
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
        self.repository = repository
        self.synchronize = synchronize
        self.photoImporter = photoImporter
        self.now = now
        self.calendar = calendar
        refreshDueStatuses()
    }

    /// 実行中の整備関連タスクをすべて破棄します。
    deinit {
        syncTask?.cancel()
        mutationTask?.cancel()
        photoImportTask?.cancel()
    }

    /// 1件の型付き操作を整備状態と副作用へ反映します。
    ///
    /// 責務: 保存・同期・写真などの副作用を起こす操作だけを扱い、残りは状態遷移へ渡します。
    /// - Parameter action: PlatformまたはAppから通知された操作。
    func send(_ action: MaintenanceAction) {
        switch action {
        case let .accountIdentifierChanged(identifier): activateAccount(identifier)
        case let .vehiclesChanged(vehicles): MaintenanceListTransitions.updateVehicles(vehicles, in: &state)
        case let .photoSelected(url): startPhotoImport(at: url)
        case let .photoDataAdded(data): appendPhoto(data)
        case .saveRequested: startSaveDraft()
        case .refreshRequested: startSynchronize()
        case .confirmationAccepted: acceptConfirmation()
        default:
            applyTransition(action)
            if state.draft == nil {
                photoImportTask?.cancel()
                photoImportTask = nil
            }
        }
        refreshDueStatuses()
    }

    /// メンテナンス状況を注入された時刻で計算し直します。
    ///
    /// 責務: 記録・走行距離・選択車両の変化を、保存された `dueStatuses` へ反映します。
    private func refreshDueStatuses() {
        let statuses = Self.dueStatuses(for: state, now: now(), calendar: calendar)
        if statuses != state.dueStatuses { state.dueStatuses = statuses }
    }

    /// 選択車両のメンテナンス状況を求めます。
    ///
    /// 責務: 選択車両の記録と最新の走行距離から、部品ごとの次回目安までの残りを求めます。
    private static func dueStatuses(for state: MaintenanceState, now: Date, calendar: Calendar) -> [MaintenanceDueStatus] {
        guard let vehicleID = state.selectedVehicleID else { return [] }
        return MaintenanceDueStatusCalculator.statuses(
            records: state.records,
            vehicleID: vehicleID,
            catalog: state.catalog,
            currentOdometer: state.odometerReadings[vehicleID],
            now: now,
            calendar: calendar
        )
    }

    /// 副作用のない操作を状態遷移へ振り分けます。
    ///
    /// 責務: 一覧、入力、確認の遷移を順に試し、処理した遷移で止めます。
    /// - Parameter action: 通知された操作。
    private func applyTransition(_ action: MaintenanceAction) {
        if MaintenanceListTransitions.apply(action, to: &state) { return }
        if MaintenanceDraftTransitions.apply(action, to: &state, now: now()) { return }
        _ = MaintenanceConfirmationTransitions.apply(action, to: &state)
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
        let expectedGeneration = accountGeneration
        syncTask = Task { [weak self] in
            await self?.loadLocalThenSynchronize(expectedAccount: normalized, expectedGeneration: expectedGeneration)
        }
    }

    /// 進行中のすべての整備関連非同期タスクをキャンセルして解放します。
    ///
    /// 責務: アカウント切替やサインアウト時に残存するタスク参照を一括で停止します。
    private func cancelAllTasks() {
        syncTask?.cancel()
        syncTask = nil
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
    /// 責務: 承認された取り消しは入力を破棄し、削除は削除墓石の保存へ進めます。
    private func acceptConfirmation() {
        switch MaintenanceConfirmationTransitions.takeAccepted(from: &state) {
        case .discardChanges:
            photoImportTask?.cancel()
            photoImportTask = nil
            MaintenanceDraftTransitions.finishEditing(in: &state)
        case let .delete(id):
            guard let expectedAccount = accountIdentifier else { return }
            let expectedGeneration = accountGeneration
            mutationTask?.cancel()
            mutationTask = Task { [weak self] in
                await self?.deleteRecord(id: id, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
            }
        case nil: break
        }
    }

    /// 選択写真URLの読込タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 既存の写真取込をキャンセルし、現在のアカウント世代に紐づく取込タスクを起動します。
    private func startPhotoImport(at url: URL) {
        guard state.draft != nil, let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        photoImportTask?.cancel()
        photoImportTask = Task { [weak self] in
            await self?.importPhoto(at: url, expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        }
    }

    /// 編集入力の保存タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 既存の保存・削除タスクをキャンセルし、現在のアカウント世代に紐づく保存タスクを起動します。
    private func startSaveDraft() {
        guard let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        mutationTask?.cancel()
        mutationTask = Task { [weak self] in
            await self?.saveDraft(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        }
    }

    /// ローカルとCloudKitの同期タスクを世代捕捉付きで開始します。
    ///
    /// 責務: 既存の同期タスクをキャンセルし、現在のアカウント世代に紐づく同期タスクを起動します。
    private func startSynchronize() {
        guard let expectedAccount = accountIdentifier else { return }
        let expectedGeneration = accountGeneration
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            await self?.synchronizeRecords(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        }
    }

    /// 選択写真を現在の編集入力へ追加します。
    ///
    /// 責務: 1件の選択URLを読み込み追跡可能な写真エビデンスへ変換します。
    private func importPhoto(at url: URL, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration), state.draft != nil else { return }
        do {
            let data = try await photoImporter.importPhoto(at: url)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            appendPhoto(data)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.failureKey = "maintenance.error.photo"
        }
    }

    /// 読み込み済みの画像データを現在の編集入力へ追加します。
    ///
    /// 責務: 空データは追加せず失敗を示し、それ以外は撮影日時つきの写真として足します。
    /// - Parameter data: 画像データ。
    private func appendPhoto(_ data: Data) {
        guard state.draft != nil else { return }
        guard !data.isEmpty else {
            state.failureKey = "maintenance.error.photo"
            return
        }
        state.draft?.photos.append(MaintenancePhoto(data: data, capturedAt: now()))
        state.failureKey = nil
    }

    /// 現在の編集入力を入力チェックのうえ車両別Domain記録として保存します。
    ///
    /// 責務: 問題があれば保存せず `draftIssues` に示し、なければローカル保存してCloudKit同期へ進めます。
    private func saveDraft(expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration),
              let draft = state.draft else { return }
        let issues = MaintenanceDraftValidator.issues(for: draft)
        state.draftIssues = issues
        guard issues.isEmpty else { return }
        state.phase = .saving
        let record = draft.makeRecord(updatedAt: now())
        do {
            try await repository.save(record, for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            photoImportTask?.cancel()
            photoImportTask = nil
            MaintenanceDraftTransitions.finishEditing(in: &state)
            syncTask?.cancel()
            syncTask = nil
            await synchronizeRecords(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.phase = .failed
            state.failureKey = "maintenance.error.save"
        }
    }

    /// 指定記録を削除墓石へ変換して全端末へ同期します。
    ///
    /// 責務: 1件の整備記録へ削除日時を設定しローカル保存後に同期します。
    private func deleteRecord(id: MaintenanceRecordID, expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration),
              var record = state.records.first(where: { $0.id == id }) else { return }
        let timestamp = now()
        record.deletedAt = timestamp
        record.updatedAt = timestamp
        do {
            try await repository.save(record, for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            photoImportTask?.cancel()
            photoImportTask = nil
            MaintenanceDraftTransitions.finishEditing(in: &state)
            syncTask?.cancel()
            syncTask = nil
            await synchronizeRecords(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.phase = .failed
            state.failureKey = "maintenance.error.delete"
        }
    }

    /// ローカル記録を先に表示してからCloudKit双方向同期を実行します。
    ///
    /// 責務: 1件のアカウントについてオフライン表示を確保した後に遠隔同期します。
    private func loadLocalThenSynchronize(expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.phase = .syncing
        do {
            let localRecords = try await repository.records(for: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.records = Self.visible(localRecords)
            refreshDueStatuses()
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.phase = .failed
            state.failureKey = "maintenance.error.load"
            return
        }
        await synchronizeRecords(expectedAccount: expectedAccount, expectedGeneration: expectedGeneration)
    }

    /// 現在アカウントのローカル記録とCloudKit記録を同期します。
    ///
    /// 責務: 1件のアカウントに対する同期結果を一覧と同期状態へ反映します。
    private func synchronizeRecords(expectedAccount: String, expectedGeneration: UInt) async {
        guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
        state.phase = .syncing
        do {
            let synchronized = try await synchronize.execute(accountIdentifier: expectedAccount)
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.records = synchronized
            refreshDueStatuses()
            state.lastSynchronizedAt = now()
            state.phase = .idle
            state.failureKey = nil
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            let fallback = (try? await repository.records(for: expectedAccount)) ?? []
            guard isCurrentAccount(expectedAccount, generation: expectedGeneration) else { return }
            state.records = Self.visible(fallback)
            refreshDueStatuses()
            state.phase = .failed
            state.failureKey = "maintenance.error.sync"
        }
    }

    /// 削除墓石を除き、実施日時の新しい順に並べます。
    ///
    /// 責務: 保存先から読んだ記録を一覧表示用に整えます。
    private static func visible(_ records: [MaintenanceRecord]) -> [MaintenanceRecord] {
        records.filter { $0.deletedAt == nil }.sorted { $0.performedAt > $1.performedAt }
    }
}
