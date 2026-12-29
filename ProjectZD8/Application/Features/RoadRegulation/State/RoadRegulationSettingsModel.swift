import Foundation
import Observation
import ZD8Domain

/// 交通規制データの管理画面の操作を、ユースケースの呼び出しと状態の遷移へ変換するモデルです。
///
/// - 判定と遷移の規則は `RoadRegulationSettingsState` が持ち、このモデルは Action をユースケースへつなぐだけです。
/// - 画面を開いた時(`appeared`)は手元の版を読み、残骸を掃除するだけで、通信しません。一覧は「更新を確認」の時だけ取りに行きます。
/// - 取り込み・確認・削除・掃除はメインスレッドの外で行います。モデルが破棄されると、実行中の Task をすべて取り消します。
/// - 取り込みは、先に始めた掃除と削除が終わってから始めます(取り込み中の版を掃除で消さないため)。
@MainActor
@Observable
final class RoadRegulationSettingsModel {
    /// 画面が描画する状態。
    private(set) var state: RoadRegulationSettingsState

    /// 有効な版の読み取り。
    @ObservationIgnored private let list: ListRoadRegulationDatasetsUseCase
    /// 取り込み。
    @ObservationIgnored private let importer: ImportRoadRegulationDatasetUseCase
    /// 複数県の一括取り込み。
    @ObservationIgnored private let batchImporter: BatchImportRoadRegulationDatasetsUseCase
    /// 削除。
    @ObservationIgnored private let remover: RemoveRoadRegulationDatasetUseCase
    /// 一覧の取得。
    @ObservationIgnored private let catalog: FetchRoadRegulationCatalogUseCase
    /// 残骸の掃除。
    @ObservationIgnored private let purge: PurgeRoadRegulationLeftoversUseCase
    /// 現在時刻。
    @ObservationIgnored private let now: () -> Date
    /// 有効な版の更新・削除が確定した時の通知。
    @ObservationIgnored private let datasetsDidChange: @MainActor () -> Void
    /// 失敗の分類。
    @ObservationIgnored private let classifier = RoadRegulationImportErrorClassifier()
    /// 実行中の単県取り込み。
    @ObservationIgnored private var importTask: Task<Void, Never>?
    /// 実行中の一括取り込み。
    @ObservationIgnored private var batchImportTask: Task<Void, Never>?
    /// 実行中の一覧の確認。
    @ObservationIgnored private var catalogTask: Task<Void, Never>?
    /// 実行中の削除。
    @ObservationIgnored private var removalTask: Task<Void, Never>?
    /// 実行中の掃除。
    @ObservationIgnored private var purgeTask: Task<Void, Never>?
    /// 掃除タスクの世代番号。
    @ObservationIgnored private var purgeGeneration: UInt = 0
    /// 削除タスクの世代番号。
    @ObservationIgnored private var removalGeneration: UInt = 0
    /// 一括取り込み状態の購読先。
    @ObservationIgnored private var batchObservers: [UUID: AsyncStream<RoadRegulationBatchImportState>.Continuation] = [:]

    /// 一括取り込み状態の最新値と以降の変化を流すストリームです(購読開始時に現在値を1回送出します)。
    var batchImportUpdates: AsyncStream<RoadRegulationBatchImportState> {
        let observerID = UUID()
        let current = state.batchImport
        return AsyncStream { continuation in
            batchObservers[observerID] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.batchObservers.removeValue(forKey: observerID)
                }
            }
            continuation.yield(current)
        }
    }

    /// ユースケースを受け取り、版を読む前の状態で始めます。
    ///
    /// 責務: 画面の操作に使うユースケース・時刻・変更通知を保持します(版は `appeared` で読みます)。
    /// - Parameters:
    ///   - list: 有効な版の読み取り。
    ///   - importer: 取り込み。
    ///   - remover: 削除。
    ///   - catalog: 一覧の取得。
    ///   - purge: 残骸の掃除。
    ///   - batchImporter: 複数県の一括取り込み(`nil` 時は `importer` と `catalog` から組み立てます)。
    ///   - now: 現在時刻。
    ///   - datasetsDidChange: 取り込み完了・削除完了で有効な版が変わった時の通知。
    init(
        list: ListRoadRegulationDatasetsUseCase,
        importer: ImportRoadRegulationDatasetUseCase,
        remover: RemoveRoadRegulationDatasetUseCase,
        catalog: FetchRoadRegulationCatalogUseCase,
        purge: PurgeRoadRegulationLeftoversUseCase,
        batchImporter: BatchImportRoadRegulationDatasetsUseCase? = nil,
        now: @escaping () -> Date = Date.init,
        datasetsDidChange: @escaping @MainActor () -> Void = {}
    ) {
        self.list = list
        self.importer = importer
        self.batchImporter = batchImporter ?? BatchImportRoadRegulationDatasetsUseCase(importer: importer, catalogFetcher: catalog)
        self.remover = remover
        self.catalog = catalog
        self.purge = purge
        self.now = now
        self.datasetsDidChange = datasetsDidChange
        state = .initial(datasets: [])
    }

    /// 実行中の Task と状態購読をすべて終了します。
    deinit {
        importTask?.cancel()
        batchImportTask?.cancel()
        catalogTask?.cancel()
        removalTask?.cancel()
        purgeTask?.cancel()
        batchObservers.values.forEach { $0.finish() }
    }

    /// 画面の操作を受け取ります。
    ///
    /// 責務: 1件の操作を、状態の遷移とユースケースの呼び出しへ振り分けます。
    /// - Parameter action: 画面から送られた操作。
    func send(_ action: RoadRegulationSettingsAction) {
        switch action {
        case .appeared: appear()
        case .checkUpdatesRequested: checkUpdates()
        case let .downloadRequested(prefecture): startImport(of: prefecture)
        case .cancelRequested: cancelImport()
        case .batchUpdateRequested, .batchRetryRequested, .batchErrorDismissed:
            handleBatchAction(action)
        case .removeRequested, .removeConfirmed, .removeCancelled, .errorDismissed:
            handleRemovalOrErrorAction(action)
        }
    }

    /// 一括更新に関する操作を振り分けます。
    ///
    /// 責務: 一括更新の開始・部分失敗の再試行・結果表示の閉鎖を処理します。
    /// - Parameter action: 画面から送られた一括関連の操作。
    private func handleBatchAction(_ action: RoadRegulationSettingsAction) {
        switch action {
        case .batchUpdateRequested:
            startBatchImport(prefectures: state.updatablePrefectures)
        case .batchRetryRequested:
            if state.batchImport.canRetry {
                startBatchImport(prefectures: state.batchImport.remainingPrefectures)
            }
        case .batchErrorDismissed:
            let previous = state.batchImport
            state.dismissBatchResult()
            notifyBatchObservers(ifChangedFrom: previous)
        default:
            break
        }
    }

    /// 削除確認とエラー閉鎖の操作を振り分けます。
    ///
    /// 責務: 削除の確認・確定・取消および単県エラー表示の閉鎖を処理します。
    /// - Parameter action: 画面から送られた削除またはエラー閉鎖の操作。
    private func handleRemovalOrErrorAction(_ action: RoadRegulationSettingsAction) {
        switch action {
        case let .removeRequested(prefecture): state.requestRemoval(of: prefecture)
        case .removeConfirmed: confirmRemoval()
        case .removeCancelled: state.pendingRemoval = nil
        case .errorDismissed: state.presentedError = nil
        default: break
        }
    }

    /// 複数都道府県の一括取り込みを始めます(解析画面ポートおよび設定画面の一括更新・再試行から呼ばれます)。
    ///
    /// 責務: 単県・一括・掃除・削除と排他制御した上で、先行の掃除・削除の完了後に一括取り込みを実行します。
    /// - Parameter prefectures: 取り込む対象県一覧(空や進行中時は開始しません)。
    func startBatchImport(prefectures: [JapanesePrefectureCode]) {
        guard !state.isImportingAny else { return }
        if state.catalogStatus == .checking {
            catalogTask?.cancel()
            catalogTask = nil
            state.setCatalogStatus(.notChecked)
        }
        let previousBatch = state.batchImport
        let targets = state.beginBatchImport(prefectures: prefectures)
        guard !targets.isEmpty else { return }
        notifyBatchObservers(ifChangedFrom: previousBatch)
        let precedingTasks = [purgeTask, removalTask].compactMap { $0 }
        let batchImporter = batchImporter
        let catalog = state.catalogStatus.catalog
        batchImportTask = Task { [weak self] in
            for task in precedingTasks {
                await task.value
            }
            guard !Task.isCancelled, let self else { return }
            let execution = batchImporter.start(for: targets, catalog: catalog)
            await self.consumeBatch(execution)
        }
    }

    /// 画面を開いた時に、手元の版を読み、取り込み中でなければ残骸を掃除します。
    ///
    /// 責務: 版を読み直し、単県・一括取り込みや先行掃除が無ければ掃除をメインスレッドの外で走らせます(通信はしません)。
    private func appear() {
        reloadDatasets()
        guard !state.isImportingAny, purgeTask == nil else { return }
        let purge = purge
        purgeGeneration &+= 1
        let generation = purgeGeneration
        purgeTask = Task { [weak self] in
            do {
                try await purge.execute()
            } catch {
                self?.present(error)
            }
            if self?.purgeGeneration == generation {
                self?.purgeTask = nil
            }
        }
    }

    /// 一覧の確認を始めます。
    ///
    /// 責務: 確認中・取り込み中でなければ確認中にし、結果を状態へ反映する Task を走らせます。
    private func checkUpdates() {
        guard state.catalogStatus != .checking, !state.isImportingAny else { return }
        state.setCatalogStatus(.checking)
        let catalog = catalog
        catalogTask = Task { [weak self] in
            do {
                let result = try await catalog.execute()
                guard !Task.isCancelled, let self else { return }
                self.state.setCatalogStatus(.checked(at: self.now(), catalog: result))
                self.catalogTask = nil
            } catch {
                guard !Task.isCancelled, let self else { return }
                let mapped = self.classifier.importError(for: error, fallback: .catalogUnavailable)
                self.state.setCatalogStatus(mapped.map(RoadRegulationCatalogCheckStatus.failed) ?? .notChecked)
                self.catalogTask = nil
            }
        }
    }

    /// 県の取り込みを始めます。
    ///
    /// 責務: 状態を取り込み中にし、先の掃除と削除を待ってから事象の流れを状態へ反映する Task を走らせます。
    /// - Parameter prefecture: 取り込む県。
    private func startImport(of prefecture: JapanesePrefectureCode) {
        guard state.beginImport(of: prefecture) else { return }
        let precedingTasks = [purgeTask, removalTask].compactMap { $0 }
        let importer = importer
        let catalog = state.catalogStatus.catalog
        importTask = Task { [weak self] in
            for task in precedingTasks {
                await task.value
            }
            guard !Task.isCancelled, let self else { return }
            let execution = importer.start(for: prefecture, catalog: catalog)
            await self.consume(execution)
        }
    }

    /// 単県取り込みの事象の流れを最後まで読み、裏の取り込みタスクの終了まで待ってから終えます。
    ///
    /// 責務: 進捗・完了・失敗を状態へ反映し、正常・失敗・取り消しのいずれでも `waitUntilFinished` 後に `importTask` を解放します。
    /// - Parameter execution: 取り込みの事象の流れと完了待機の組。
    private func consume(_ execution: RoadRegulationImportStream) async {
        var finished = false
        do {
            for try await event in execution.events {
                guard !Task.isCancelled else { break }
                switch event {
                case let .progress(phase):
                    state.updateImport(phase)
                case let .completed(dataset):
                    finished = true
                    state.completeImport(with: dataset)
                    datasetsDidChange()
                }
            }
        } catch {
            finished = true
            if !Task.isCancelled {
                importFailed(error)
            }
        }
        await execution.waitUntilFinished()
        guard !Task.isCancelled else { return }
        if !finished {
            state.cancelImport()
        }
        importTask = nil
    }

    /// 一括取り込みの事象の流れを最後まで読み、裏タスク終了待機と成功件数 > 0 時の完了通知を行います。
    ///
    /// 責務: 各県の進捗・完了および先頭一覧を状態へ即時反映し、バッチ全体の終了後に1回だけ変更を通知します。
    /// - Parameter execution: 一括取り込みの事象の流れと完了待機の組。
    private func consumeBatch(_ execution: BatchImportRoadRegulationDatasetsUseCase.Stream) async {
        var completedAny = false
        var finishedNormally = false
        do {
            for try await event in execution.events {
                guard !Task.isCancelled else { break }
                let previousBatch = state.batchImport
                state.applyBatchEvent(event, catalogCheckedAt: now())
                notifyBatchObservers(ifChangedFrom: previousBatch)
                if case let .finished(result) = event {
                    finishedNormally = true
                    completedAny = !result.completedDatasets.isEmpty
                }
            }
        } catch {
            // CancellationError 等は裏タスク完了待機後に後処理します。
        }
        await execution.waitUntilFinished()
        guard !Task.isCancelled else { return }
        batchImportTask = nil
        if !finishedNormally {
            let previousBatch = state.batchImport
            completedAny = state.batchImport.hasPartialSuccess
            state.finishBatchCancellation()
            notifyBatchObservers(ifChangedFrom: previousBatch)
        }
        if completedAny {
            datasetsDidChange()
        }
    }

    /// 取り込みを中止します。
    ///
    /// 責務: 一括取り込み中なら一括中止へ振り分け、単県中なら実タスク完了を待ってから残骸を掃除します。
    private func cancelImport() {
        if batchImportTask != nil || state.batchImport.isRunning {
            cancelBatchImport()
            return
        }
        guard let runningTask = importTask else {
            state.cancelImport()
            return
        }
        runningTask.cancel()
        importTask = nil
        state.cancelImport()
        let previousPurge = purgeTask
        let purge = purge
        purgeGeneration &+= 1
        let generation = purgeGeneration
        purgeTask = Task { [weak self] in
            await previousPurge?.value
            await runningTask.value
            try? await purge.execute()
            if self?.purgeGeneration == generation {
                self?.purgeTask = nil
            }
        }
    }

    /// 一括取り込みを中止し、裏タスク完了と残骸掃除が終わるまで待機してから待機状態へ戻します。
    ///
    /// 責務: 状態を `.cancelling` にして後続操作を排他ロックし、実タスクと掃除の完了後に待機復帰と必要時の変更通知を行います。
    private func cancelBatchImport() {
        guard let runningTask = batchImportTask else {
            let previousBatch = state.batchImport
            state.finishBatchCancellation()
            notifyBatchObservers(ifChangedFrom: previousBatch)
            return
        }
        let hadCompleted = state.batchImport.hasPartialSuccess
        let beforeDatasetIDs = Set(state.rows.compactMap(\.dataset?.id))
        runningTask.cancel()
        batchImportTask = nil
        let previousBatch = state.batchImport
        state.beginBatchCancellation()
        notifyBatchObservers(ifChangedFrom: previousBatch)
        let previousPurge = purgeTask
        let purge = purge
        purgeGeneration &+= 1
        let generation = purgeGeneration
        purgeTask = Task { [weak self] in
            await previousPurge?.value
            await runningTask.value
            try? await purge.execute()
            guard let self else { return }
            if self.purgeGeneration == generation {
                self.purgeTask = nil
            }
            self.reloadDatasets()
            let afterDatasetIDs = Set(self.state.rows.compactMap(\.dataset?.id))
            let cancellingBatch = self.state.batchImport
            self.state.finishBatchCancellation()
            self.notifyBatchObservers(ifChangedFrom: cancellingBatch)
            if hadCompleted || beforeDatasetIDs != afterDatasetIDs {
                self.datasetsDidChange()
            }
        }
    }

    /// 削除の確認を受けて、先行する掃除と削除を待ってから削除を走らせます。
    ///
    /// 責務: 削除する県が決まれば、進行中の掃除・削除の完了後にメインスレッドの外で削除し、結果を状態へ反映します。
    private func confirmRemoval() {
        guard let prefecture = state.confirmRemoval() else { return }
        let precedingTasks = [purgeTask, removalTask].compactMap { $0 }
        let remover = remover
        removalGeneration &+= 1
        let generation = removalGeneration
        removalTask = Task { [weak self] in
            for task in precedingTasks {
                await task.value
            }
            guard !Task.isCancelled else {
                if self?.removalGeneration == generation {
                    self?.removalTask = nil
                }
                return
            }
            do {
                try await remover.execute(prefecture: prefecture)
                self?.removalCompleted(prefecture)
            } catch {
                self?.present(error)
            }
            if self?.removalGeneration == generation {
                self?.removalTask = nil
            }
        }
    }

    /// 削除の完了を反映します。
    ///
    /// 責務: 行を未取得に戻し、手元の版を読み直した上で変更を通知します。
    /// - Parameter prefecture: 削除した県。
    private func removalCompleted(_ prefecture: JapanesePrefectureCode) {
        state.completeRemoval(of: prefecture)
        reloadDatasets()
        datasetsDidChange()
    }

    /// 手元の有効な版を読み直します。
    ///
    /// 責務: 版の一覧を状態へ反映し、読めなければエラーを出します(空の一覧に潰しません)。
    private func reloadDatasets() {
        do {
            state.replaceDatasets(try list.execute())
        } catch {
            present(error)
        }
    }

    /// 取り込みの失敗を反映します。
    ///
    /// 責務: 取り消しなら中止として、それ以外は失敗として状態へ反映します。
    /// - Parameter error: 失敗。
    private func importFailed(_ error: any Error) {
        guard let importError = classifier.importError(for: error, fallback: .storageUnavailable) else {
            state.cancelImport()
            return
        }
        state.failImport(importError)
    }

    /// 失敗を画面に出します。
    ///
    /// 責務: 取り消し以外の失敗を、取り込みのエラーとして画面に出します。
    /// - Parameter error: 失敗。
    private func present(_ error: any Error) {
        guard let importError = classifier.importError(for: error, fallback: .storageUnavailable) else { return }
        state.presentedError = importError
    }

    /// 一括取り込み状態に変化があれば購読先へ最新状態を通知します。
    ///
    /// 責務: 変化前と一致する時は余計な通知を送らず、変化時のみ全購読ストリームへ送出します。
    /// - Parameter previous: 更新前の一括取り込み状態。
    private func notifyBatchObservers(ifChangedFrom previous: RoadRegulationBatchImportState) {
        let current = state.batchImport
        guard current != previous else { return }
        batchObservers.values.forEach { $0.yield(current) }
    }
}
