import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RoadRegulationBatchImportAdapter` の状態スナップショット変換・ストリーム中継・操作委譲を検証します。
@MainActor
final class RoadRegulationBatchImportAdapterTests: XCTestCase {
    private typealias Values = RoadRegulationTestValues

    private var imports: RoadRegulationImportHarness!

    override func setUp() async throws {
        try await super.setUp()
        imports = try RoadRegulationImportHarness()
        imports.source.replaceCatalog(with: RoadRegulationSettingsModelHarness.catalog())
    }

    override func tearDown() async throws {
        imports.tearDown()
        imports = nil
        try await super.tearDown()
    }

    /// 責務: `snapshot(from:)` が待機・一覧取得・全単県詳細段階・中止・完了の各 `Phase` を正しく変換することを確かめます。
    func testSnapshotFromStateMapsRunningCancellingAndCompletedPhases() {
        let keys = RoadRegulationSettingsTextKeys()
        let hokkaido = Values.prefecture(1)
        let tokyo = Values.prefecture(13)
        let osaka = Values.prefecture(27)

        XCTAssertEqual(RoadRegulationBatchImportAdapter.snapshot(from: .idle), .idle)

        let fetching = RoadRegulationBatchImportState(
            phase: .fetchingCatalog,
            targetPrefectures: [tokyo, osaka],
            completedPrefectures: [],
            remainingPrefectures: [tokyo, osaka]
        )
        let fetchingSnapshot = RoadRegulationBatchImportAdapter.snapshot(from: fetching, settingsKeys: keys)
        XCTAssertEqual(fetchingSnapshot.phase, .fetchingCatalog)
        XCTAssertEqual(fetchingSnapshot.targetPrefectures, [tokyo, osaka])
        XCTAssertEqual(fetchingSnapshot.remainingPrefectures, [tokyo, osaka])
        XCTAssertEqual(fetchingSnapshot.overallProgress, fetching.overallProgress)

        let phases: [RoadRegulationImportPhase] = [
            .preparing,
            .fetchingCatalog,
            .downloading(RoadRegulationTransferProgress(receivedBytes: 50, expectedBytes: 100)),
            .importing(RoadRegulationArchiveReadProgress(processedCompressedBytes: 4, totalCompressedBytes: 8), importedCount: 4),
            .activating,
            .cleaningUp,
        ]
        for detail in phases {
            let state = RoadRegulationBatchImportState(
                phase: .importing(prefecture: tokyo, detail: detail),
                targetPrefectures: [hokkaido, tokyo],
                completedPrefectures: [hokkaido],
                remainingPrefectures: [tokyo]
            )
            let snapshot = RoadRegulationBatchImportAdapter.snapshot(from: state, settingsKeys: keys)
            XCTAssertEqual(snapshot.phase, .importing(prefecture: tokyo, detailKey: keys.phaseKey(for: detail)))
            XCTAssertEqual(snapshot.overallProgress, state.overallProgress, accuracy: 0.0001)
        }

        let cancelling = RoadRegulationBatchImportState(
            phase: .cancelling,
            targetPrefectures: [hokkaido, tokyo],
            completedPrefectures: [hokkaido],
            remainingPrefectures: [tokyo]
        )
        let cancellingSnapshot = RoadRegulationBatchImportAdapter.snapshot(from: cancelling, settingsKeys: keys)
        XCTAssertEqual(cancellingSnapshot.phase, .cancelling)
        XCTAssertEqual(cancellingSnapshot.completedPrefectures, [hokkaido])
        XCTAssertEqual(cancellingSnapshot.overallProgress, cancelling.overallProgress, accuracy: 0.0001)

        let completed = RoadRegulationBatchImportState(
            phase: .completed(completedCount: 2),
            targetPrefectures: [hokkaido, tokyo],
            completedPrefectures: [hokkaido, tokyo],
            remainingPrefectures: []
        )
        let completedSnapshot = RoadRegulationBatchImportAdapter.snapshot(from: completed, settingsKeys: keys)
        XCTAssertEqual(completedSnapshot.phase, .completed(completedCount: 2))
        XCTAssertEqual(completedSnapshot.overallProgress, 1.0)
    }

    /// 責務: `snapshot(from:)` が部分失敗の全エラー種別（先頭一覧失敗・県単位失敗）を文言キーへ変換することを確かめます。
    func testSnapshotFromStateMapsPartiallyFailedErrors() {
        let keys = RoadRegulationSettingsTextKeys()
        let tokyo = Values.prefecture(13)
        let osaka = Values.prefecture(27)
        let errors: [RoadRegulationImportError] = [
            .catalogUnavailable, .catalogFormatChanged, .prefectureNotInCatalog, .downloadFailed,
            .archiveInvalid, .csvFormatChanged, .noRegulationsInArchive, .insufficientStorage, .storageUnavailable,
        ]
        for error in errors {
            let catalogFailed = RoadRegulationBatchImportState(
                phase: .partiallyFailed(failedPrefecture: nil, error: error),
                targetPrefectures: [tokyo],
                completedPrefectures: [],
                remainingPrefectures: [tokyo]
            )
            let catalogSnapshot = RoadRegulationBatchImportAdapter.snapshot(from: catalogFailed, settingsKeys: keys)
            XCTAssertEqual(
                catalogSnapshot.phase,
                .partiallyFailed(failedPrefecture: nil, errorKey: keys.errorKey(for: error))
            )

            let prefFailed = RoadRegulationBatchImportState(
                phase: .partiallyFailed(failedPrefecture: osaka, error: error),
                targetPrefectures: [tokyo, osaka],
                completedPrefectures: [tokyo],
                remainingPrefectures: [osaka]
            )
            let prefSnapshot = RoadRegulationBatchImportAdapter.snapshot(from: prefFailed, settingsKeys: keys)
            XCTAssertEqual(
                prefSnapshot.phase,
                .partiallyFailed(failedPrefecture: osaka, errorKey: keys.errorKey(for: error))
            )
        }
    }

    /// 責務: `startBatchImport` / `retryRemainingBatchImport` / `dismissBatchResult` が設定モデルへ委譲され `currentSnapshot` に反映されることを確かめます。
    func testStartRetryAndDismissDelegateToSettingsModelAndUpdateCurrentSnapshot() async throws {
        let tokyo = Values.prefecture(13)
        let okinawa = Values.prefecture(47)
        let sourceProxy = RoadRegulationPrefectureSourceProxy(base: imports.source)
        sourceProxy.setDownloadFailure(.downloadFailed, for: okinawa)
        var didChangeCount = 0
        let model = makeSettingsModel(source: sourceProxy) { didChangeCount += 1 }
        let adapter = RoadRegulationBatchImportAdapter(settingsModel: model)

        model.send(.appeared)
        guard await waitUntil("初期掃除完了", { self.imports.datasets.purgeCount >= 1 }) else { return }
        XCTAssertEqual(adapter.currentSnapshot, .idle)

        adapter.startBatchImport(prefectures: [okinawa, tokyo])
        guard await waitUntil("部分失敗停止", { adapter.currentSnapshot.phase.isPartiallyFailed }) else { return }

        XCTAssertEqual(
            adapter.currentSnapshot.phase,
            .partiallyFailed(failedPrefecture: okinawa, errorKey: "road_regulation.error.download_failed")
        )
        XCTAssertEqual(adapter.currentSnapshot.completedPrefectures, [tokyo])
        XCTAssertEqual(adapter.currentSnapshot.remainingPrefectures, [okinawa])
        XCTAssertTrue(adapter.currentSnapshot.canRetry)
        XCTAssertEqual(didChangeCount, 1)

        sourceProxy.setDownloadFailure(nil, for: okinawa)
        adapter.retryRemainingBatchImport()
        guard await waitUntil("残余再試行完了", { adapter.currentSnapshot.phase == .completed(completedCount: 1) }) else { return }
        XCTAssertEqual(didChangeCount, 2)

        adapter.dismissBatchResult()
        XCTAssertEqual(adapter.currentSnapshot, .idle)
    }

    /// 責務: `cancelBatchImport` が設定モデルへ中止を委譲し `.cancelling` を経て `.idle` へ戻ることを確かめます。
    func testCancelBatchImportDelegatesAndTransitionsThroughCancellingToIdle() async throws {
        let tokyo = Values.prefecture(13)
        let model = makeSettingsModel(source: imports.source)
        let adapter = RoadRegulationBatchImportAdapter(settingsModel: model)
        model.send(.appeared)
        guard await waitUntil("初期掃除完了", { self.imports.datasets.purgeCount >= 1 }) else { return }

        imports.source.downloadGate.close()
        adapter.startBatchImport(prefectures: [tokyo])
        guard await waitUntil("ダウンロード待機", { self.imports.source.downloadGate.isWaiting }) else { return }

        adapter.cancelBatchImport()
        XCTAssertEqual(adapter.currentSnapshot.phase, .cancelling)

        imports.source.downloadGate.open()
        guard await waitUntil("中止完了", { adapter.currentSnapshot == .idle }) else { return }
    }

    /// 責務: `observeSnapshots()` が初期値と連続遷移を中継し、購読の早期終了後もモデル側へ悪影響が出ないことを確かめます。
    func testObserveSnapshotsForwardsStreamAndHandlesEarlyTerminationSafely() async throws {
        let tokyo = Values.prefecture(13)
        let okinawa = Values.prefecture(47)
        let model = makeSettingsModel(source: imports.source)
        let adapter = RoadRegulationBatchImportAdapter(settingsModel: model)
        model.send(.appeared)
        guard await waitUntil("初期掃除完了", { self.imports.datasets.purgeCount >= 1 }) else { return }

        var observed: [SessionRoadRegulationBatchImportSnapshot.Phase] = []
        let observerTask = Task {
            for await snapshot in adapter.observeSnapshots() {
                observed.append(snapshot.phase)
                if case .completed = snapshot.phase { break }
            }
        }
        defer { observerTask.cancel() }

        adapter.startBatchImport(prefectures: [tokyo])
        guard await waitUntil("1回目一括完了", { adapter.currentSnapshot.phase == .completed(completedCount: 1) }) else { return }
        _ = await observerTask.value

        XCTAssertEqual(observed.first, .idle)
        XCTAssertTrue(observed.contains(.fetchingCatalog))
        XCTAssertTrue(observed.contains { phase in
            if case .importing(prefecture: tokyo, detailKey: _) = phase { return true }
            return false
        })
        XCTAssertEqual(observed.last, .completed(completedCount: 1))

        adapter.dismissBatchResult()

        // 早期終了した購読があっても後続の操作が正常に完了する
        var earlyObservedCount = 0
        let earlyTask = Task {
            for await _ in adapter.observeSnapshots() {
                earlyObservedCount += 1
                break
            }
        }
        _ = await earlyTask.value
        XCTAssertEqual(earlyObservedCount, 1)

        adapter.startBatchImport(prefectures: [okinawa])
        guard await waitUntil("2回目一括完了", { adapter.currentSnapshot.phase == .completed(completedCount: 1) }) else { return }
    }

    /// 責務: テスト用の一括設定モデルを組み立てます。
    private func makeSettingsModel(
        source: any RoadRegulationSourcePort,
        datasetsDidChange: @escaping @MainActor () -> Void = {}
    ) -> RoadRegulationSettingsModel {
        let importer = ImportRoadRegulationDatasetUseCase(
            source: source,
            archiveReader: imports.reader,
            datasets: imports.datasets,
            capacity: imports.capacity,
            grid: RoadRegulationGrid(),
            now: { Values.fixedNow }
        )
        let catalog = FetchRoadRegulationCatalogUseCase(source: source)
        return RoadRegulationSettingsModel(
            list: ListRoadRegulationDatasetsUseCase(datasets: imports.datasets),
            importer: importer,
            remover: RemoveRoadRegulationDatasetUseCase(datasets: imports.datasets),
            catalog: catalog,
            purge: PurgeRoadRegulationLeftoversUseCase(datasets: imports.datasets, source: source),
            batchImporter: BatchImportRoadRegulationDatasetsUseCase(importer: importer, catalogFetcher: catalog),
            now: { Values.fixedNow },
            datasetsDidChange: datasetsDidChange
        )
    }

    /// 責務: 条件成立まで期限つきで待機します。
    private func waitUntil(
        _ description: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async -> Bool {
        await LocationRecordingBoundedWaiter.waitUntil(description, file: file, line: line, condition: condition)
    }
}
