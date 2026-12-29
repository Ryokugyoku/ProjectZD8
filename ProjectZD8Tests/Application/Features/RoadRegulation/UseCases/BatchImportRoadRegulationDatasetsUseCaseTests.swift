import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `BatchImportRoadRegulationDatasetsUseCase` の直列一括取り込み・一覧共有・部分失敗保持・中止安全待機を検証します。
@MainActor
final class BatchImportRoadRegulationDatasetsUseCaseTests: XCTestCase {
    private typealias Values = RoadRegulationTestValues
    private var harness: RoadRegulationImportHarness!
    private var sourceProxy: RoadRegulationPrefectureSourceProxy!

    override func setUp() async throws {
        try await super.setUp()
        harness = try RoadRegulationImportHarness()
        harness.source.replaceCatalog(with: RoadRegulationSettingsModelHarness.catalog())
        sourceProxy = RoadRegulationPrefectureSourceProxy(base: harness.source)
    }

    override func tearDown() async throws {
        harness.tearDown()
        sourceProxy = nil
        harness = nil
        try await super.tearDown()
    }

    /// 対象県が空配列の時は通信も取り込みも行わず、空の成功結果で即座に終了することを確かめます。
    ///
    /// 責務: 空入力の境界値で不要な一覧取得やエラーが発生しないことを保証します。
    func testEmptyTargetsFinishImmediatelyWithoutCatalogFetch() async throws {
        let existingCatalog = RoadRegulationSettingsModelHarness.catalog()
        let events = try await collectAllEvents(prefectures: [], catalog: existingCatalog)

        let expected = BatchImportRoadRegulationDatasetsUseCase.Result(
            completedDatasets: [],
            failure: nil,
            remainingPrefectures: [],
            resolvedCatalog: existingCatalog
        )
        XCTAssertEqual(events, [.finished(expected)])
        XCTAssertTrue(expected.isSucceeded)
        XCTAssertEqual(harness.source.catalogCallCount, 0)
        XCTAssertTrue(harness.source.downloadedEntries.isEmpty)
    }

    /// 重複や順不同の対象県は県コード昇順に正規化され、未確認一覧を先頭で1回だけ取得して全県で共有することを確かめます。
    ///
    /// 責務: `.fetchingCatalog` / `.catalogResolved` 通知・直列取り込み順・共有一覧再利用を検証します。
    func testUnresolvedCatalogFetchesOnceAndImportsSortedUniquePrefectures() async throws {
        let events = try await collectAllEvents(
            prefectures: [Values.prefecture(47), Values.prefecture(13), Values.prefecture(47)],
            catalog: nil
        )

        let expectedCatalog = RoadRegulationSettingsModelHarness.catalog()
        XCTAssertEqual(harness.source.catalogCallCount, 1)
        XCTAssertEqual(harness.source.downloadedEntries.map(\.prefecture), [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertEqual(harness.datasets.currentActiveDatasets.map(\.prefecture), [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertTrue(harness.source.remainingFiles.isEmpty)

        XCTAssertEqual(events.first, .fetchingCatalog)
        XCTAssertTrue(events.contains(.catalogResolved(expectedCatalog)))
        XCTAssertTrue(events.contains(.prefectureStarted(Values.prefecture(13), completedCount: 0, totalCount: 2)))
        XCTAssertTrue(events.contains(.prefectureStarted(Values.prefecture(47), completedCount: 1, totalCount: 2)))

        guard case let .finished(result)? = events.last else {
            return XCTFail("最後のイベントが .finished ではありません: \(events)")
        }
        XCTAssertTrue(result.isSucceeded)
        XCTAssertNil(result.failure)
        XCTAssertTrue(result.remainingPrefectures.isEmpty)
        XCTAssertEqual(result.completedDatasets.map(\.prefecture), [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertEqual(result.resolvedCatalog, expectedCatalog)
    }

    /// 確認済み一覧を渡した時は一覧を取り直さず、その一覧を使って全県を直列に取り込むことを確かめます。
    ///
    /// 責務: 確認済みカタログ再利用時に `.fetchingCatalog` が流れず通信回数が抑えられることを保証します。
    func testProvidedCatalogIsReusedWithoutFetching() async throws {
        let provided = RoadRegulationSettingsModelHarness.catalog()
        let events = try await collectAllEvents(
            prefectures: [Values.prefecture(27), Values.prefecture(1)],
            catalog: provided
        )

        XCTAssertEqual(harness.source.catalogCallCount, 0)
        XCTAssertFalse(events.contains(.fetchingCatalog))
        XCTAssertEqual(harness.source.downloadedEntries.map(\.prefecture), [Values.prefecture(1), Values.prefecture(27)])
        guard case let .finished(result)? = events.last else {
            return XCTFail("終了イベントがありません")
        }
        XCTAssertTrue(result.isSucceeded)
        XCTAssertEqual(result.resolvedCatalog, provided)
    }

    /// 先頭の一覧取得で失敗した時は `prefecture == nil` の失敗と全対象県を残余として返すことを確かめます。
    ///
    /// 責務: カタログ通信・形式エラーおよび不明エラーのフォールバック分類を確認します。
    func testCatalogFetchFailureReturnsAllTargetsAsRemaining() async throws {
        harness.source.failCatalog(with: .catalogFormatChanged)
        let targets = [Values.prefecture(47), Values.prefecture(13)]
        let events = try await collectAllEvents(prefectures: targets, catalog: nil)

        XCTAssertEqual(events.first, .fetchingCatalog)
        guard case let .finished(result)? = events.last else {
            return XCTFail("終了イベントがありません")
        }
        XCTAssertFalse(result.isSucceeded)
        XCTAssertTrue(result.completedDatasets.isEmpty)
        XCTAssertEqual(
            result.failure,
            BatchImportRoadRegulationDatasetsUseCase.Failure(prefecture: nil, error: .catalogFormatChanged)
        )
        XCTAssertEqual(result.remainingPrefectures, [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertNil(result.resolvedCatalog)
        XCTAssertTrue(harness.source.downloadedEntries.isEmpty)
    }

    /// 先頭の一覧取得で分類外のエラーが投げられた場合は `.catalogUnavailable` へフォールバックすることを確かめます。
    ///
    /// 責務: 非 `RoadRegulationImportError` 例外が安全に分類されることを確認します。
    func testCatalogUnexpectedErrorFallsBackToCatalogUnavailable() async throws {
        struct UnexpectedCatalogError: Error {}
        sourceProxy.setCatalogError(UnexpectedCatalogError())

        let events = try await collectAllEvents(prefectures: [Values.prefecture(13)], catalog: nil)
        guard case let .finished(result)? = events.last else {
            return XCTFail("終了イベントがありません")
        }
        XCTAssertEqual(
            result.failure,
            BatchImportRoadRegulationDatasetsUseCase.Failure(prefecture: nil, error: .catalogUnavailable)
        )
    }

    /// 途中の県で失敗しても先行して完了した県は保持され、失敗県と後続県が残余として返され再試行で全県完了することを確かめます。
    ///
    /// 責務: 部分失敗の保持・後続抑止・`remainingPrefectures` を用いた再試行フローを検証します。
    func testPartialFailurePreservesCompletedDatasetsAndSupportsRetryOfRemaining() async throws {
        let targets = [Values.prefecture(1), Values.prefecture(13), Values.prefecture(47)]
        sourceProxy.setDownloadFailure(.downloadFailed, for: Values.prefecture(13))

        let firstEvents = try await collectAllEvents(prefectures: targets, catalog: nil)
        guard case let .finished(firstResult)? = firstEvents.last else {
            return XCTFail("初回終了イベントがありません")
        }

        XCTAssertFalse(firstResult.isSucceeded)
        XCTAssertEqual(firstResult.completedDatasets.map(\.prefecture), [Values.prefecture(1)])
        XCTAssertEqual(
            firstResult.failure,
            BatchImportRoadRegulationDatasetsUseCase.Failure(prefecture: Values.prefecture(13), error: .downloadFailed)
        )
        XCTAssertEqual(firstResult.remainingPrefectures, [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertEqual(harness.datasets.currentActiveDatasets.map(\.prefecture), [Values.prefecture(1)])
        XCTAssertTrue(harness.datasets.importingDatasetIDs.isEmpty)
        XCTAssertTrue(harness.source.remainingFiles.isEmpty)

        // 失敗原因を解消して残余県のみを再試行
        sourceProxy.setDownloadFailure(nil, for: Values.prefecture(13))
        let retryEvents = try await collectAllEvents(
            prefectures: firstResult.remainingPrefectures,
            catalog: firstResult.resolvedCatalog
        )
        guard case let .finished(retryResult)? = retryEvents.last else {
            return XCTFail("再試行終了イベントがありません")
        }

        XCTAssertTrue(retryResult.isSucceeded)
        XCTAssertEqual(retryResult.completedDatasets.map(\.prefecture), [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertTrue(retryResult.remainingPrefectures.isEmpty)
        XCTAssertEqual(
            harness.datasets.currentActiveDatasets.map(\.prefecture),
            [Values.prefecture(1), Values.prefecture(13), Values.prefecture(47)]
        )
    }

    /// 対象県が配布一覧に存在しない場合は `.prefectureNotInCatalog` として報告されることを確かめます。
    ///
    /// 責務: 一覧未掲載県の失敗詳細と残余県返却を確認します。
    func testPrefectureMissingFromCatalogReportsPrefectureNotInCatalog() async throws {
        let provided = RoadRegulationSettingsModelHarness.catalog() // 1, 13, 27, 47 のみ
        let events = try await collectAllEvents(prefectures: [Values.prefecture(1), Values.prefecture(2)], catalog: provided)

        guard case let .finished(result)? = events.last else {
            return XCTFail("終了イベントがありません")
        }
        XCTAssertEqual(result.completedDatasets.map(\.prefecture), [Values.prefecture(1)])
        XCTAssertEqual(
            result.failure,
            BatchImportRoadRegulationDatasetsUseCase.Failure(prefecture: Values.prefecture(2), error: .prefectureNotInCatalog)
        )
        XCTAssertEqual(result.remainingPrefectures, [Values.prefecture(2)])
    }

    /// 消費側が2県目の取り込み中に取り消すと、後続へ進まず、`waitUntilFinished` 完了までに途中の版と一時ファイルを掃除することを確かめます。
    ///
    /// 責務: キャンセル伝播・先行完了県の保持・途中県の安全な後始末完了待機を保証します。
    func testCancellationStopsSubsequentPrefecturesAndCleansUpBeforeWaitUntilFinishedReturns() async throws {
        var script = RoadRegulationImportHarness.defaultScript()
        script.blockBeforeRecordIndex = 1
        harness.reader.replaceScript(script)
        harness.reader.gate.close()

        let stream = makeUseCase().start(
            for: [Values.prefecture(1), Values.prefecture(13), Values.prefecture(47)],
            catalog: RoadRegulationSettingsModelHarness.catalog()
        )
        let firstCompletedExpectation = expectation(description: "1県目完了")
        let consumer = Task { [self] in
            await self.consumeUntilCancelled(stream: stream.events, onFirstCompleted: {
                firstCompletedExpectation.fulfill()
            })
        }

        // 1県目の読み取り停止中に2県目のダウンロード門を閉じてから1県目を通す
        guard await harness.waitUntil("1県目の読み取り停止", { self.harness.reader.gate.isWaiting }) else { return }
        harness.source.downloadGate.close()
        harness.reader.gate.open()
        await fulfillment(of: [firstCompletedExpectation], timeout: 3.0)

        // 2県目のダウンロード停止中に読み取り門を閉じて2県目の読み取りで確実に止める
        guard await harness.waitUntil("2県目のダウンロード停止", { self.harness.source.downloadGate.isWaiting }) else { return }
        harness.reader.gate.close()
        harness.source.downloadGate.open()
        guard await harness.waitUntil("2県目の読み取り停止", { self.harness.reader.gate.isWaiting }) else { return }

        consumer.cancel()
        harness.reader.gate.open()
        let resultSummary = await consumer.value
        await stream.waitUntilFinished()

        XCTAssertTrue(resultSummary.receivedFirst)
        XCTAssertTrue(resultSummary.caughtCancellation)
        XCTAssertEqual(harness.datasets.currentActiveDatasets.map(\.prefecture), [Values.prefecture(1)])
        XCTAssertTrue(harness.datasets.importingDatasetIDs.isEmpty)
        XCTAssertTrue(harness.source.remainingFiles.isEmpty)
        XCTAssertFalse(harness.source.downloadedEntries.contains { $0.prefecture == Values.prefecture(47) })
    }

    /// 1県目完了を通知しつつ取り消しまでイベントを消費します。
    ///
    /// 責務: キャンセル検証用の非同期ストリーム消費を切り出してネストを浅く保ちます。
    private nonisolated func consumeUntilCancelled(
        stream: AsyncThrowingStream<BatchImportRoadRegulationDatasetsUseCase.Event, any Error>,
        onFirstCompleted: @Sendable () -> Void
    ) async -> (receivedFirst: Bool, caughtCancellation: Bool) {
        var receivedFirst = false
        do {
            for try await event in stream {
                guard case let .prefectureCompleted(dataset, _, _) = event else { continue }
                guard dataset.prefecture == Values.prefecture(1) else { continue }
                receivedFirst = true
                onFirstCompleted()
            }
            return (receivedFirst, false)
        } catch is CancellationError {
            return (receivedFirst, true)
        } catch {
            return (receivedFirst, false)
        }
    }

    /// 検証対象の `BatchImportRoadRegulationDatasetsUseCase` を組み立てます。
    ///
    /// 責務: 県別エラー注入可能な `sourceProxy` を使ったユースケースを返します。
    private func makeUseCase() -> BatchImportRoadRegulationDatasetsUseCase {
        let importer = ImportRoadRegulationDatasetUseCase(
            source: sourceProxy,
            archiveReader: harness.reader,
            datasets: harness.datasets,
            capacity: harness.capacity,
            grid: RoadRegulationGrid(),
            now: { Values.fixedNow }
        )
        let fetcher = FetchRoadRegulationCatalogUseCase(source: sourceProxy)
        return BatchImportRoadRegulationDatasetsUseCase(importer: importer, catalogFetcher: fetcher)
    }

    /// ストリームを最後まで収集してイベント列を返します。
    ///
    /// 責務: タイムアウト保護つきで一括取り込みの全イベントを集めます。
    private func collectAllEvents(
        prefectures: [JapanesePrefectureCode],
        catalog: RoadRegulationCatalog?
    ) async throws -> [BatchImportRoadRegulationDatasetsUseCase.Event] {
        let stream = makeUseCase().start(for: prefectures, catalog: catalog)
        return try await drain(stream)
    }

    /// ストリームの消費と `waitUntilFinished` 待機をまとめて実行します。
    ///
    /// 責務: 全イベント収集後に裏タスクの完了待機まで確実に終わらせます。
    private func drain(
        _ stream: BatchImportRoadRegulationDatasetsUseCase.Stream
    ) async throws -> [BatchImportRoadRegulationDatasetsUseCase.Event] {
        var events: [BatchImportRoadRegulationDatasetsUseCase.Event] = []
        for try await event in stream.events {
            events.append(event)
        }
        await stream.waitUntilFinished()
        return events
    }
}
