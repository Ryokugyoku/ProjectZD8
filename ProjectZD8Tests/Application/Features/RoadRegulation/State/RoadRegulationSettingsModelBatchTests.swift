import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RoadRegulationSettingsModel` の複数県一括取り込み・排他制御・中止・部分失敗再試行・通知条件を検証します。
@MainActor
final class RoadRegulationSettingsModelBatchTests: XCTestCase {
    private typealias Values = RoadRegulationTestValues
    private var harness: RoadRegulationSettingsModelHarness!

    override func setUp() async throws {
        try await super.setUp()
        harness = try RoadRegulationSettingsModelHarness()
    }

    override func tearDown() async throws {
        harness.tearDown()
        harness = nil
        try await super.tearDown()
    }

    /// 確認済み一覧がある状態の一括取得は一覧を再取得せず、`batchImportUpdates` を通じて状態を通知し、`datasetsDidChange` を完了時に1回だけ発火することを確かめます。
    ///
    /// 責務: 一覧再利用・中間 `.importing` 遷移・全県直列反映・`datasetsDidChange` 1回発火・購読ストリーム通知を確認します。
    func testBatchImportReusesCheckedCatalogNotifiesObserversAndFiresDatasetsDidChangeOnce() async throws {
        var didChangeCount = 0
        let proxy = RoadRegulationSettingsPhase6RepositoryProxy(base: harness.imports.datasets)
        let model = makeBatchModel(repository: proxy, source: harness.imports.source) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { proxy.events.contains(.purgeFinished(1)) }) else { return }

        model.send(.checkUpdatesRequested)
        guard await harness.waitUntil("一覧確認済み", {
            if case .checked = model.state.catalogStatus { true } else { false }
        }) else { return }

        var observedPhases: [RoadRegulationBatchImportState.Phase] = []
        let observerTask = Task {
            for await batchState in model.batchImportUpdates {
                observedPhases.append(batchState.phase)
                if case .completed = batchState.phase { break }
            }
        }
        defer { observerTask.cancel() }

        model.startBatchImport(prefectures: [Values.prefecture(47), Values.prefecture(13)])
        guard await harness.waitUntil("一括完了", { model.state.batchImport.phase == .completed(completedCount: 2) }) else { return }
        _ = await observerTask.value

        XCTAssertEqual(harness.imports.source.catalogCallCount, 1)
        XCTAssertEqual(didChangeCount, 1)
        XCTAssertEqual(model.state.rows[12].dataset?.prefecture, Values.prefecture(13))
        XCTAssertEqual(model.state.rows[46].dataset?.prefecture, Values.prefecture(47))
        XCTAssertEqual(observedPhases.first, .idle)
        XCTAssertFalse(observedPhases.contains(.fetchingCatalog))
        XCTAssertTrue(observedPhases.contains { phase in
            if case .importing(prefecture: Values.prefecture(13), detail: _) = phase { return true }
            return false
        })
        XCTAssertTrue(observedPhases.contains { phase in
            if case .importing(prefecture: Values.prefecture(47), detail: _) = phase { return true }
            return false
        })
        XCTAssertEqual(observedPhases.last, .completed(completedCount: 2))
    }

    /// 一覧未確認での一括取得は先頭で1回一覧を取得し、`catalogStatus` を `.checked` に更新した上で完了時に `datasetsDidChange` を1回発火することを確かめます。
    ///
    /// 責務: カタログ未確認からの一括取得と状態同期を確認します。
    func testBatchImportWithoutCatalogResolvesCatalogAndFiresDatasetsDidChangeOnce() async throws {
        var didChangeCount = 0
        let proxy = RoadRegulationSettingsPhase6RepositoryProxy(base: harness.imports.datasets)
        let model = makeBatchModel(repository: proxy, source: harness.imports.source) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { proxy.events.contains(.purgeFinished(1)) }) else { return }

        model.startBatchImport(prefectures: [Values.prefecture(13), Values.prefecture(27)])
        guard await harness.waitUntil("一括完了", { model.state.batchImport.phase == .completed(completedCount: 2) }) else { return }

        XCTAssertEqual(harness.imports.source.catalogCallCount, 1)
        XCTAssertEqual(didChangeCount, 1)
        if case let .checked(at, catalog) = model.state.catalogStatus {
            XCTAssertEqual(at, Values.fixedNow)
            XCTAssertEqual(catalog, RoadRegulationSettingsModelHarness.catalog())
        } else {
            XCTFail("catalogStatus が .checked になっていません: \(model.state.catalogStatus)")
        }
    }

    /// 一覧確認中(`.checking`)に `startBatchImport` を呼ぶと進行中の確認タスクをキャンセルして `.notChecked` に戻し、一括取り込みを開始することを確かめます。
    ///
    /// 責務: `.checking` 状態からの割り込み開始と確認タスクのキャンセルを検証します。
    func testStartBatchImportWhileCheckingCancelsCatalogTaskAndStartsBatchImport() async throws {
        var didChangeCount = 0
        let model = makeBatchModel(repository: harness.imports.datasets, source: harness.imports.source) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { self.harness.imports.datasets.purgeCount >= 1 }) else { return }

        harness.imports.source.catalogGate.close()
        model.send(.checkUpdatesRequested)
        guard await harness.waitUntil("一覧確認待ち", {
            model.state.catalogStatus == .checking && self.harness.imports.source.catalogGate.isWaiting
        }) else { return }

        model.startBatchImport(prefectures: [Values.prefecture(13)])
        XCTAssertEqual(model.state.catalogStatus, .notChecked)
        XCTAssertEqual(model.state.batchImport.phase, .fetchingCatalog)

        guard await harness.waitUntil("一括側の一覧待ち", {
            self.harness.imports.source.catalogCallCount == 2 && self.harness.imports.source.catalogGate.isWaiting
        }) else { return }

        harness.imports.source.catalogGate.open()
        guard await harness.waitUntil("一括完了", { model.state.batchImport.phase == .completed(completedCount: 1) }) else { return }

        XCTAssertEqual(harness.imports.source.catalogCallCount, 2)
        XCTAssertEqual(didChangeCount, 1)
        XCTAssertEqual(model.state.rows[12].dataset?.prefecture, Values.prefecture(13))
        if case .checked = model.state.catalogStatus {
        } else {
            XCTFail("一括完了後に catalogStatus が .checked になっていません: \(model.state.catalogStatus)")
        }
    }

    /// 設定画面の `batchUpdateRequested` は更新がある県だけを一括更新し、`batchErrorDismissed` で待機状態に戻ることを確かめます。
    ///
    /// 責務: 設定画面一括更新 Action と結果閉鎖 Action の動作を確認します。
    func testBatchUpdateRequestedUpdatesOnlyUpdatableAndDismissClearsResult() async throws {
        let stale13 = Values.dataset(Values.prefecture(13), month: Values.month(2026, 8), stamp: "202610010000")
        let current47 = Values.dataset(Values.prefecture(47), month: Values.month(2026, 9), stamp: Values.publicationStamp)
        harness.seed([stale13, current47])
        let model = makeBatchModel(repository: harness.imports.datasets, source: harness.imports.source)
        model.send(.appeared)
        guard await harness.waitUntil("初期読込", { model.state.rows[12].dataset == stale13 }) else { return }

        model.send(.checkUpdatesRequested)
        guard await harness.waitUntil("一覧確認済み", {
            if case .checked = model.state.catalogStatus { true } else { false }
        }) else { return }
        XCTAssertEqual(model.state.updatablePrefectures, [Values.prefecture(13)])

        model.send(.batchUpdateRequested)
        guard await harness.waitUntil("一括更新完了", { model.state.batchImport.phase == .completed(completedCount: 1) }) else { return }

        XCTAssertEqual(harness.imports.source.downloadedEntries.map(\.prefecture), [Values.prefecture(13)])
        XCTAssertEqual(model.state.rows[12].dataset?.publicationStamp, Values.publicationStamp)

        model.send(.batchErrorDismissed)
        XCTAssertEqual(model.state.batchImport, .idle)
    }

    /// 一括取り込み進行中は `appeared` の掃除・単県取り込み・削除・一覧確認がすべて排他ブロックされることを確かめます。
    ///
    /// 責務: 一括取り込みと `PurgeRoadRegulationLeftoversUseCase` 等との相互排他を保証します。
    func testBatchImportBlocksPurgeSingleImportRemovalAndCatalogCheck() async throws {
        let okinawa = Values.dataset(Values.prefecture(47))
        harness.seed([okinawa])
        let model = makeBatchModel(repository: harness.imports.datasets, source: harness.imports.source)
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { self.harness.imports.datasets.purgeCount >= 1 }) else { return }

        model.send(.removeRequested(Values.prefecture(47)))
        harness.imports.source.downloadGate.close()
        model.startBatchImport(prefectures: [Values.prefecture(13)])
        guard await harness.waitUntil("ダウンロード待機", {
            self.harness.imports.source.downloadGate.isWaiting && model.state.isImportingAny
        }) else { return }

        let purgesBefore = harness.imports.datasets.purgeCount
        model.send(.appeared)
        model.send(.downloadRequested(Values.prefecture(1)))
        model.send(.checkUpdatesRequested)
        model.send(.removeConfirmed)
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(harness.imports.datasets.purgeCount, purgesBefore)
        XCTAssertEqual(harness.imports.source.downloadedEntries.map(\.prefecture), [Values.prefecture(13)])
        XCTAssertTrue(harness.imports.datasets.retiredPrefectures.isEmpty)
        XCTAssertEqual(model.state.rows[46].dataset, okinawa)
        XCTAssertTrue(model.state.rows[0].isBlockedByOtherImport)
        XCTAssertFalse(model.state.rows[0].canStartDownload)

        harness.imports.source.downloadGate.open()
        guard await harness.waitUntil("一括完了", { !model.state.isImportingAny }) else { return }
    }

    /// 単県取り込み中は `startBatchImport` が排他ブロックされることを確かめます。
    ///
    /// 責務: 単県取り込みと一括取り込みの逆方向排他を確認します。
    func testSingleImportBlocksStartBatchImport() async throws {
        let model = makeBatchModel(repository: harness.imports.datasets, source: harness.imports.source)
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { self.harness.imports.datasets.purgeCount >= 1 }) else { return }

        harness.imports.source.downloadGate.close()
        model.send(.downloadRequested(Values.prefecture(47)))
        guard await harness.waitUntil("単県ダウンロード待機", {
            self.harness.imports.source.downloadGate.isWaiting && model.state.importingPrefecture == Values.prefecture(47)
        }) else { return }

        model.startBatchImport(prefectures: [Values.prefecture(13)])
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(model.state.batchImport, .idle)
        XCTAssertEqual(harness.imports.source.downloadedEntries.map(\.prefecture), [Values.prefecture(47)])

        harness.imports.source.downloadGate.open()
        guard await harness.waitUntil("単県完了", { !model.state.isImportingAny }) else { return }
    }

    /// 一括取り込みの中止は実タスク停止と `purge` 完了まで `.cancelling` で後続操作をブロックし、1件以上成功時のみ `datasetsDidChange` を発火することを確かめます。
    ///
    /// 責務: 中止後の掃除完了待機と再合流時の通知条件を検証します。
    func testCancelBatchImportWaitsForTaskAndPurgeCompletionAndFiresDidChangeOnlyIfCompleted() async throws {
        var didChangeCount = 0
        let proxy = RoadRegulationSettingsPhase6RepositoryProxy(base: harness.imports.datasets)
        let model = makeBatchModel(repository: proxy, source: harness.imports.source) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { proxy.events.contains(.purgeFinished(1)) }) else { return }

        var script = RoadRegulationImportHarness.defaultScript()
        script.blockBeforeRecordIndex = 1
        harness.imports.reader.replaceScript(script)
        harness.imports.reader.gate.close()

        let purgeGate5 = RoadRegulationTestGate(isOpen: false)
        defer { purgeGate5.open() }
        proxy.setPurgeGate(purgeGate5, forCall: 5)

        model.startBatchImport(prefectures: [Values.prefecture(1), Values.prefecture(13)])
        guard await harness.waitUntil("1県目読み取り停止", { self.harness.imports.reader.gate.isWaiting }) else { return }
        harness.imports.source.downloadGate.close()
        harness.imports.reader.gate.open()
        guard await harness.waitUntil("1県目完了と2県目ダウンロード停止", {
            model.state.batchImport.completedCount == 1 && self.harness.imports.source.downloadGate.isWaiting
        }) else { return }

        harness.imports.reader.gate.close()
        harness.imports.source.downloadGate.open()
        guard await harness.waitUntil("2県目読み取り停止", { self.harness.imports.reader.gate.isWaiting }) else { return }

        model.send(.cancelRequested)
        XCTAssertEqual(model.state.batchImport.phase, .cancelling)
        XCTAssertTrue(model.state.isImportingAny)

        model.startBatchImport(prefectures: [Values.prefecture(47)])
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(model.state.batchImport.phase, .cancelling)

        harness.imports.reader.gate.open()
        guard await harness.waitUntil("5回目purge停止", { purgeGate5.isWaiting }) else { return }
        XCTAssertEqual(model.state.batchImport.phase, .cancelling)
        XCTAssertEqual(didChangeCount, 0)

        purgeGate5.open()
        guard await harness.waitUntil("中止と掃除完了", { !model.state.isImportingAny }) else { return }

        XCTAssertEqual(model.state.batchImport, .idle)
        XCTAssertEqual(didChangeCount, 1)
        XCTAssertEqual(harness.imports.datasets.currentActiveDatasets.map(\.prefecture), [Values.prefecture(1)])
        XCTAssertTrue(harness.imports.datasets.importingDatasetIDs.isEmpty)
        XCTAssertFalse(harness.imports.source.downloadedEntries.contains { $0.prefecture == Values.prefecture(47) })
    }

    /// 1件も完了しないまま一括取り込みを中止した場合は `datasetsDidChange` が発火しないことを確かめます。
    ///
    /// 責務: 0件成功キャンセル時の不要な変更通知抑止と掃除完了復帰を確認します。
    func testCancelBatchImportBeforeAnyCompletionDoesNotFireDatasetsDidChange() async throws {
        var didChangeCount = 0
        let model = makeBatchModel(repository: harness.imports.datasets, source: harness.imports.source) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { self.harness.imports.datasets.purgeCount >= 1 }) else { return }

        harness.imports.source.downloadGate.close()
        model.startBatchImport(prefectures: [Values.prefecture(1), Values.prefecture(13)])
        guard await harness.waitUntil("1県目ダウンロード待機", { self.harness.imports.source.downloadGate.isWaiting }) else { return }

        model.send(.cancelRequested)
        XCTAssertEqual(model.state.batchImport.phase, .cancelling)

        harness.imports.source.downloadGate.open()
        guard await harness.waitUntil("中止と掃除完了", {
            !model.state.isImportingAny && self.harness.imports.source.leftoverRemovalCount >= 2
        }) else { return }

        XCTAssertEqual(model.state.batchImport, .idle)
        XCTAssertEqual(didChangeCount, 0)
        XCTAssertTrue(harness.imports.datasets.currentActiveDatasets.isEmpty)
        XCTAssertTrue(harness.imports.datasets.importingDatasetIDs.isEmpty)
    }

    /// 先頭一覧取得失敗および先頭県失敗で0件成功のまま終了した時は `datasetsDidChange` が発火しないことを確かめます。
    ///
    /// 責務: 全県失敗時の変更通知非発火と残余再試行可能性を確認します。
    func testBatchImportAllFailureDoesNotFireDatasetsDidChange() async throws {
        var didChangeCount = 0
        let sourceProxy = RoadRegulationPrefectureSourceProxy(base: harness.imports.source)
        harness.imports.source.failCatalog(with: .catalogUnavailable)
        let model = makeBatchModel(repository: harness.imports.datasets, source: sourceProxy) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { self.harness.imports.datasets.purgeCount >= 1 }) else { return }

        model.startBatchImport(prefectures: [Values.prefecture(13), Values.prefecture(47)])
        guard await harness.waitUntil("先頭一覧失敗", { model.state.batchImport.phase.isPartiallyFailed }) else { return }

        XCTAssertEqual(model.state.batchImport.phase, .partiallyFailed(failedPrefecture: nil, error: .catalogUnavailable))
        XCTAssertTrue(model.state.batchImport.completedPrefectures.isEmpty)
        XCTAssertEqual(model.state.batchImport.remainingPrefectures, [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertTrue(model.state.batchImport.canRetry)
        XCTAssertEqual(didChangeCount, 0)
        XCTAssertNil(model.state.presentedError)

        harness.imports.source.replaceCatalog(with: RoadRegulationSettingsModelHarness.catalog())
        sourceProxy.setDownloadFailure(.downloadFailed, for: Values.prefecture(13))
        model.send(.batchRetryRequested)
        guard await harness.waitUntil("先頭県失敗", {
            model.state.batchImport.failedPrefecture == Values.prefecture(13)
        }) else { return }

        XCTAssertEqual(
            model.state.batchImport.phase,
            .partiallyFailed(failedPrefecture: Values.prefecture(13), error: .downloadFailed)
        )
        XCTAssertTrue(model.state.batchImport.completedPrefectures.isEmpty)
        XCTAssertEqual(model.state.batchImport.remainingPrefectures, [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertEqual(didChangeCount, 0)
    }

    /// 一括取り込みの部分失敗では `presentedError` を汚染せず `batchImport` のみに記録し、`batchRetryRequested` で残余を再試行できることを確かめます。
    ///
    /// 責務: 単県エラーとの分離・先行完了保持・部分失敗からの残余再試行を確認します。
    func testBatchImportPartialFailureKeepsPresentedErrorNilAndRetriesRemaining() async throws {
        var didChangeCount = 0
        let sourceProxy = RoadRegulationPrefectureSourceProxy(base: harness.imports.source)
        sourceProxy.setDownloadFailure(.downloadFailed, for: Values.prefecture(13))
        let model = makeBatchModel(repository: harness.imports.datasets, source: sourceProxy) { didChangeCount += 1 }
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除完了", { self.harness.imports.datasets.purgeCount >= 1 }) else { return }

        model.startBatchImport(prefectures: [Values.prefecture(1), Values.prefecture(13), Values.prefecture(47)])
        guard await harness.waitUntil("部分失敗停止", { model.state.batchImport.phase.isPartiallyFailed }) else { return }

        XCTAssertNil(model.state.presentedError)
        XCTAssertEqual(model.state.batchImport.failedPrefecture, Values.prefecture(13))
        XCTAssertEqual(model.state.batchImport.failureError, .downloadFailed)
        XCTAssertEqual(model.state.batchImport.remainingPrefectures, [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertEqual(model.state.rows[0].dataset?.prefecture, Values.prefecture(1))
        XCTAssertEqual(didChangeCount, 1)

        sourceProxy.setDownloadFailure(nil, for: Values.prefecture(13))
        model.send(.batchRetryRequested)
        guard await harness.waitUntil("残余再試行完了", { model.state.batchImport.phase == .completed(completedCount: 2) }) else { return }

        XCTAssertEqual(didChangeCount, 2)
        XCTAssertEqual(
            harness.imports.datasets.currentActiveDatasets.map(\.prefecture),
            [Values.prefecture(1), Values.prefecture(13), Values.prefecture(47)]
        )
    }

    /// 先行する `appeared` の掃除が完了するまで一括取り込みのダウンロードが始まらないことを確かめます。
    ///
    /// 責務: 一括開始前の先行 `purgeTask` 待機を検証します。
    func testBatchImportWaitsForPrecedingPurgeBeforeStarting() async throws {
        let proxy = RoadRegulationSettingsPhase6RepositoryProxy(base: harness.imports.datasets)
        let purgeGate1 = RoadRegulationTestGate(isOpen: false)
        defer { purgeGate1.open() }
        proxy.setPurgeGate(purgeGate1, forCall: 1)

        let model = makeBatchModel(repository: proxy, source: harness.imports.source)
        model.send(.appeared)
        guard await harness.waitUntil("初期掃除停止", { purgeGate1.isWaiting }) else { return }

        model.startBatchImport(prefectures: [Values.prefecture(13)])
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertTrue(model.state.batchImport.isActive)
        XCTAssertTrue(harness.imports.source.downloadedEntries.isEmpty)

        purgeGate1.open()
        guard await harness.waitUntil("一括完了", { model.state.batchImport.phase == .completed(completedCount: 1) }) else { return }
        XCTAssertEqual(harness.imports.source.downloadedEntries.map(\.prefecture), [Values.prefecture(13)])
    }

    /// 任意の Repository と Source で `RoadRegulationSettingsModel` を組み立てます。
    ///
    /// 責務: 一括テスト用に `datasetsDidChange` やプロキシ注入可能なモデルを返します。
    private func makeBatchModel(
        repository: any RoadRegulationDatasetRepository,
        source: any RoadRegulationSourcePort,
        datasetsDidChange: @escaping @MainActor () -> Void = {}
    ) -> RoadRegulationSettingsModel {
        let importer = ImportRoadRegulationDatasetUseCase(
            source: source,
            archiveReader: harness.imports.reader,
            datasets: repository,
            capacity: harness.imports.capacity,
            grid: RoadRegulationGrid(),
            now: { Values.fixedNow }
        )
        let catalog = FetchRoadRegulationCatalogUseCase(source: source)
        return RoadRegulationSettingsModel(
            list: ListRoadRegulationDatasetsUseCase(datasets: repository),
            importer: importer,
            remover: RemoveRoadRegulationDatasetUseCase(datasets: repository),
            catalog: catalog,
            purge: PurgeRoadRegulationLeftoversUseCase(datasets: repository, source: source),
            batchImporter: BatchImportRoadRegulationDatasetsUseCase(importer: importer, catalogFetcher: catalog),
            now: { Values.fixedNow },
            datasetsDidChange: datasetsDidChange
        )
    }
}
