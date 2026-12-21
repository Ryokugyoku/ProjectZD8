import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RoadRegulationSettingsModel` のキャンセル後直列待機・`purgeGeneration` 保護・`datasetsDidChange` 発火条件を検証します。
@MainActor
final class RoadRegulationSettingsModelPhase6Tests: XCTestCase {
    private typealias Values = RoadRegulationTestValues

    private var imports: RoadRegulationImportHarness!
    private var proxy: RoadRegulationSettingsPhase6RepositoryProxy!
    private var gates: [RoadRegulationTestGate] = []

    override func setUp() async throws {
        try await super.setUp()
        imports = try RoadRegulationImportHarness()
        imports.source.replaceCatalog(with: RoadRegulationSettingsModelHarness.catalog())
        proxy = RoadRegulationSettingsPhase6RepositoryProxy(base: imports.datasets)
    }

    override func tearDown() async throws {
        gates.forEach { $0.open() }
        gates = []
        imports.tearDown()
        proxy = nil
        imports = nil
        try await super.tearDown()
    }

    /// `cancelImport()` 直後の `startImport(of:)` は旧 `pipeline.run` 完了と `purge` 完了まで待機してから開始します。
    ///
    /// 責務: キャンセル直後の再取り込みが旧タスクの後始末や残骸掃除と競合しないことを確認します。
    func testCancelImportThenStartImportWaitsForPipelineAndPurgeCompletion() async throws {
        let model = makeModel()
        model.send(.appeared)
        guard await waitUntil("初期掃除完了", { self.proxy.events.contains(.purgeFinished(1)) }) else { return }

        var script = RoadRegulationImportHarness.defaultScript()
        script.blockBeforeRecordIndex = 1
        imports.reader.replaceScript(script)

        let purgeGate3 = makeClosedGate()
        proxy.setPurgeGate(purgeGate3, forCall: 3)

        model.send(.downloadRequested(Values.prefecture(47)))
        guard await waitUntil("読み取り停止", { self.imports.reader.gate.isWaiting }) else { return }

        model.send(.cancelRequested)
        model.send(.downloadRequested(Values.prefecture(13)))
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(imports.source.downloadedEntries.map(\.prefecture), [Values.prefecture(47)])
        XCTAssertFalse(proxy.events.contains(.purgeStarted(3)))

        imports.reader.gate.open()
        guard await waitUntil("3回目purge待機", { purgeGate3.isWaiting }) else { return }
        XCTAssertEqual(imports.source.downloadedEntries.map(\.prefecture), [Values.prefecture(47)])

        var fastScript = RoadRegulationImportHarness.defaultScript()
        fastScript.blockBeforeRecordIndex = nil
        imports.reader.replaceScript(fastScript)
        purgeGate3.open()

        guard await waitUntil("13番完了", {
            model.state.importingPrefecture == nil && self.imports.datasets.currentActiveDatasets.contains { $0.prefecture == Values.prefecture(13) }
        }) else { return }

        let discardIndex = try XCTUnwrap(proxy.events.firstIndex(of: .discard))
        let purge3FinishIndex = try XCTUnwrap(proxy.events.firstIndex(of: .purgeFinished(3)))
        let begin13Index = try XCTUnwrap(proxy.events.firstIndex(of: .beginImport(Values.prefecture(13))))
        XCTAssertLessThan(discardIndex, purge3FinishIndex)
        XCTAssertLessThan(purge3FinishIndex, begin13Index)
    }

    /// `cancelImport()` 直後の `confirmRemoval()` は旧 `pipeline.run` 完了と `purge` 完了まで削除を実行しません。
    ///
    /// 責務: キャンセル後の掃除と削除が直列化されることを確認します。
    func testCancelImportThenConfirmRemovalWaitsForPipelineAndPurgeCompletion() async throws {
        let tokyo = Values.dataset(Values.prefecture(13))
        imports.datasets.seedActive(tokyo)
        let model = makeModel()
        model.send(.appeared)
        guard await waitUntil("初期表示と掃除完了", {
            model.state.rows[12].dataset == tokyo && self.proxy.events.contains(.purgeFinished(1))
        }) else { return }

        var script = RoadRegulationImportHarness.defaultScript()
        script.blockBeforeRecordIndex = 1
        imports.reader.replaceScript(script)
        let purgeGate3 = makeClosedGate()
        proxy.setPurgeGate(purgeGate3, forCall: 3)

        model.send(.downloadRequested(Values.prefecture(47)))
        guard await waitUntil("読み取り停止", { self.imports.reader.gate.isWaiting }) else { return }

        model.send(.cancelRequested)
        model.send(.removeRequested(Values.prefecture(13)))
        model.send(.removeConfirmed)
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertFalse(proxy.events.contains(.retire(Values.prefecture(13))))

        imports.reader.gate.open()
        guard await waitUntil("3回目purge待機", { purgeGate3.isWaiting }) else { return }
        XCTAssertFalse(proxy.events.contains(.retire(Values.prefecture(13))))

        purgeGate3.open()
        guard await waitUntil("削除完了", { model.state.rows[12].dataset == nil }) else { return }

        let purge3FinishIndex = try XCTUnwrap(proxy.events.firstIndex(of: .purgeFinished(3)))
        let retireIndex = try XCTUnwrap(proxy.events.firstIndex(of: .retire(Values.prefecture(13))))
        XCTAssertLessThan(purge3FinishIndex, retireIndex)
    }

    /// 先行 `purgeTask` 完了時に `purgeGeneration` が一致しない場合は後続 `purgeTask` を消去せず、`confirmRemoval()` が後続 `purge` を待機します。
    ///
    /// 責務: 世代番号不一致時に古い掃除タスクが新しい `purgeTask` 参照を `nil` 上書きしないことを確認します。
    func testPurgeGenerationMismatchDoesNotClearNewerPurgeTask() async throws {
        let tokyo = Values.dataset(Values.prefecture(13))
        imports.datasets.seedActive(tokyo)

        let purgeGate1 = makeClosedGate()
        let purgeGate2 = makeClosedGate()
        proxy.setPurgeGate(purgeGate1, forCall: 1)
        proxy.setPurgeGate(purgeGate2, forCall: 2)

        let model = makeModel()
        model.send(.appeared)
        guard await waitUntil("1回目purge停止", { purgeGate1.isWaiting }) else { return }

        model.send(.downloadRequested(Values.prefecture(47)))
        model.send(.cancelRequested)

        purgeGate1.open()
        guard await waitUntil("2回目purge停止", { purgeGate2.isWaiting }) else { return }

        model.send(.removeRequested(Values.prefecture(13)))
        model.send(.removeConfirmed)
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertFalse(proxy.events.contains(.retire(Values.prefecture(13))), "世代不一致で2回目purgeTask参照が消えています")

        purgeGate2.open()
        guard await waitUntil("削除完了", { model.state.rows[12].dataset == nil }) else { return }
        let purge2FinishIndex = try XCTUnwrap(proxy.events.firstIndex(of: .purgeFinished(2)))
        let retireIndex = try XCTUnwrap(proxy.events.firstIndex(of: .retire(Values.prefecture(13))))
        XCTAssertLessThan(purge2FinishIndex, retireIndex)
    }

    /// `datasetsDidChange` は取り込み確定・削除確定のときだけ発火し、`appear()`・失敗・キャンセルでは発火しません。
    ///
    /// 責務: 通知コールバックが不要な場面で過剰発火せず、データ変更確定時のみ1回ずつ呼ばれることを確認します。
    func testDatasetsDidChangeFiresOnlyOnCommittedImportAndRemoval() async throws {
        let okinawa = Values.dataset(Values.prefecture(47))
        imports.datasets.seedActive(okinawa)
        var didChangeCount = 0
        let model = makeModel { didChangeCount += 1 }

        model.send(.appeared)
        guard await waitUntil("初期読込と掃除完了", {
            model.state.rows[46].dataset == okinawa && self.proxy.events.contains(.purgeFinished(1))
        }) else { return }
        XCTAssertEqual(didChangeCount, 0)

        imports.source.failDownload(with: .downloadFailed)
        model.send(.downloadRequested(Values.prefecture(13)))
        guard await waitUntil("失敗反映", { model.state.rows[12].lastFailure == .downloadFailed }) else { return }
        XCTAssertEqual(didChangeCount, 0)

        imports.source.failDownload(with: nil)
        imports.source.downloadGate.close()
        model.send(.downloadRequested(Values.prefecture(13)))
        guard await waitUntil("ダウンロード停止", { self.imports.source.downloadGate.isWaiting }) else { return }
        model.send(.cancelRequested)
        imports.source.downloadGate.open()
        guard await waitUntil("キャンセル後掃除完了", { self.proxy.events.contains(.purgeFinished(4)) }) else { return }
        XCTAssertEqual(didChangeCount, 0)

        imports.reader.gate.open()
        model.send(.downloadRequested(Values.prefecture(13)))
        guard await waitUntil("13番取り込み完了", { model.state.rows[12].dataset != nil }) else { return }
        XCTAssertEqual(didChangeCount, 1)

        model.send(.removeRequested(Values.prefecture(13)))
        model.send(.removeCancelled)
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(didChangeCount, 1)

        model.send(.removeRequested(Values.prefecture(13)))
        model.send(.removeConfirmed)
        guard await waitUntil("13番削除完了", { model.state.rows[12].dataset == nil }) else { return }
        XCTAssertEqual(didChangeCount, 2)
    }

    /// 閉じたゲートを生成して終了時解放リストへ登録します。
    ///
    /// 責務: `tearDown` での確実な再開を保証したゲートを返します。
    private func makeClosedGate() -> RoadRegulationTestGate {
        let gate = RoadRegulationTestGate(isOpen: false)
        gates.append(gate)
        return gate
    }

    /// 検証対象モデルを生成します。
    ///
    /// 責務: Proxy を接続したユースケース群と `datasetsDidChange` を持つ `RoadRegulationSettingsModel` を返します。
    private func makeModel(datasetsDidChange: @escaping @MainActor () -> Void = {}) -> RoadRegulationSettingsModel {
        let importer = ImportRoadRegulationDatasetUseCase(
            source: imports.source,
            archiveReader: imports.reader,
            datasets: proxy,
            capacity: imports.capacity,
            grid: RoadRegulationGrid(),
            batchSize: 1_000,
            now: { Values.fixedNow }
        )
        return RoadRegulationSettingsModel(
            list: ListRoadRegulationDatasetsUseCase(datasets: proxy),
            importer: importer,
            remover: RemoveRoadRegulationDatasetUseCase(datasets: proxy),
            catalog: FetchRoadRegulationCatalogUseCase(source: imports.source),
            purge: PurgeRoadRegulationLeftoversUseCase(datasets: proxy, source: imports.source),
            now: { Values.fixedNow },
            datasetsDidChange: datasetsDidChange
        )
    }

    /// 条件が満たされるまで期限付きで待機します。
    ///
    /// 責務: 非同期状態遷移の待機を共通化します。
    private func waitUntil(
        _ description: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ condition: () -> Bool
    ) async -> Bool {
        await LocationRecordingBoundedWaiter.waitUntil(description, file: file, line: line, condition: condition)
    }
}
