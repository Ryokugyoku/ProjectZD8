import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ImportRoadRegulationDatasetUseCase.start(for:catalog:)` の実タスク完了待機を検証します。
@MainActor
final class ImportRoadRegulationDatasetUseCasePhase6Tests: XCTestCase {
    private var harness: RoadRegulationImportHarness!
    private var previous: [RoadRegulationDataset] = []

    override func setUp() async throws {
        try await super.setUp()
        harness = try RoadRegulationImportHarness()
        previous = [harness.seedPreviousActive()]
    }

    override func tearDown() async throws {
        harness.tearDown()
        harness = nil
        try await super.tearDown()
    }

    /// ストリーム消費を途中でキャンセルしても、`waitUntilFinished()` は裏の `pipeline.run` 後始末完了まで待機します。
    ///
    /// 責務: `AsyncThrowingStream` 終了後でもゲート解放による `discard`・ZIP 削除完了まで `waitUntilFinished()` が返らないことを確認します。
    func testWaitUntilFinishedWaitsForBackgroundPipelineCleanupAfterStreamCancellation() async throws {
        var script = RoadRegulationImportHarness.defaultScript()
        script.records = (0..<4).map { .regulation(RoadRegulationTestValues.eastwardLineDraft("P\($0)")) }
        script.blockBeforeRecordIndex = 1
        harness.reader.replaceScript(script)

        let execution = harness.makeUseCase(batchSize: 1).start(
            for: RoadRegulationImportHarness.prefecture,
            catalog: nil
        )
        let consumerTask = Task {
            for try await _ in execution.events {}
        }
        guard await harness.waitUntil("読み取りで止まる", { harness.reader.gate.isWaiting }) else { return }

        consumerTask.cancel()
        _ = await consumerTask.result

        var finished = false
        let waitTask = Task {
            await execution.waitUntilFinished()
            finished = true
        }
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertFalse(finished, "裏の pipeline.run が完了する前に waitUntilFinished() が戻ってはいけません")
        XCTAssertTrue(harness.datasets.discardedIDs.isEmpty)

        harness.reader.gate.open()
        await waitTask.value

        XCTAssertTrue(finished)
        XCTAssertEqual(harness.datasets.discardedIDs.count, 1)
        harness.assertNothingLeftBehind(previouslyActive: previous)
    }

    /// 正常完了時も `start(for:catalog:)` のストリームが `.completed` を流し、`waitUntilFinished()` が完了します。
    ///
    /// 責務: 正常経路で `start(for:catalog:)` と `waitUntilFinished()` が破綻なく完了することを確認します。
    func testStartEmitsCompletedAndWaitUntilFinishedCompletesOnSuccess() async throws {
        harness.reader.gate.open()
        let execution = harness.makeUseCase().start(
            for: RoadRegulationImportHarness.prefecture,
            catalog: RoadRegulationTestValues.catalog([RoadRegulationImportHarness.prefecture])
        )

        let outcome = await RoadRegulationImportHarness.collect(execution.events)
        await execution.waitUntilFinished()

        XCTAssertNil(outcome.failure)
        XCTAssertEqual(harness.datasets.activations.count, 1)
        XCTAssertTrue(outcome.events.contains { if case .completed = $0 { true } else { false } })
    }
}
