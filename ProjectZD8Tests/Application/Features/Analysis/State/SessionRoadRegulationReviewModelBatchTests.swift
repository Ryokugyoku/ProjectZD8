import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionRoadRegulationReviewModel` の通過県案内状態・一括取得連携・M-1（`.completed` 残留対策）回帰を検証します。
@MainActor
final class SessionRoadRegulationReviewModelBatchTests: XCTestCase {
    private typealias Values = SessionRoadRegulationReviewModelTestValues

    private static let tokyo = RoadRegulationTestValues.prefecture(13)
    private static let kanagawa = RoadRegulationTestValues.prefecture(14)

    private var batchPort = SessionRoadRegulationBatchImportPortFake()
    private lazy var harness = SessionRoadRegulationReviewModelHarness(batchImportPort: batchPort)

    override func tearDown() async throws {
        harness.openAllGates()
        try await super.tearDown()
    }

    /// 責務: 一部県のみ取得済みで `.loaded` になっても、残り未取得・要更新通過県があれば案内対象になることを確かめます。
    func testLoadedWithPartialCoverageKeepsActionablePrefecturesAndShowsCard() async {
        let availability = SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: [Self.kanagawa],
            outdatedPrefectureCodes: [Self.tokyo]
        )
        harness.enqueue(.success(.reviewed(Values.standardReview())), prefectureAvailability: availability)

        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.loaded)

        XCTAssertEqual(harness.state.prefectureAvailability, availability)
        XCTAssertTrue(harness.state.prefectureAvailability.hasActionablePrefectures)
        XCTAssertTrue(harness.state.shouldShowBatchImportCard)
        XCTAssertTrue(harness.state.canStartBatchImport)
        XCTAssertEqual(batchPort.startedPrefecturesHistory, [])
        XCTAssertEqual(batchPort.observeCallCount, 1)
    }

    /// 責務: `.noRegulationData` 時も通過県が保持されて案内対象となり、`.noTrack` 時は通過県が空になることを確かめます。
    func testNoRegulationDataPreservesAvailabilityAndNoTrackClearsIt() async {
        let offlineMissingOnly = SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: [Self.tokyo, Self.kanagawa],
            outdatedPrefectureCodes: []
        )
        harness.enqueue(.success(.noRegulationData), prefectureAvailability: offlineMissingOnly)

        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)

        XCTAssertEqual(harness.state.prefectureAvailability, offlineMissingOnly)
        XCTAssertTrue(harness.state.prefectureAvailability.outdatedPrefectureCodes.isEmpty)
        XCTAssertTrue(harness.state.shouldShowBatchImportCard)
        XCTAssertTrue(harness.state.canStartBatchImport)
        XCTAssertEqual(batchPort.startedPrefecturesHistory, [])

        harness.enqueue(.success(.noTrack), prefectureAvailability: offlineMissingOnly)
        harness.send(.regulationDatasetsChanged)
        await harness.waitForStatus(.noTrack)

        XCTAssertEqual(harness.state.prefectureAvailability, .empty)
        XCTAssertFalse(harness.state.shouldShowBatchImportCard)
        XCTAssertFalse(harness.state.canStartBatchImport)
    }

    /// 責務: ワンタップ一括取得トリガーで対象県一覧が渡され、対象無し・進行中・評価中はガードされることを確かめます。
    func testBatchImportRequestedStartsWithTargetPrefecturesAndGuardsInvalidStates() async {
        let availability = SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: [Self.kanagawa],
            outdatedPrefectureCodes: [Self.tokyo]
        )
        harness.enqueue(.success(.reviewed(Values.standardReview())), prefectureAvailability: availability)
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.loaded)

        harness.send(.batchImportRequested)
        XCTAssertEqual(batchPort.startedPrefecturesHistory, [[Self.tokyo, Self.kanagawa]])

        batchPort.emit(
            SessionRoadRegulationBatchImportSnapshot(
                phase: .importing(prefecture: Self.tokyo, detailKey: "step.downloading"),
                targetPrefectures: [Self.tokyo, Self.kanagawa],
                remainingPrefectures: [Self.tokyo, Self.kanagawa]
            )
        )
        await harness.waitUntil("batch importing reflected") {
            self.harness.state.batchImport.isRunning
        }

        harness.send(.batchImportRequested)
        XCTAssertEqual(batchPort.startedPrefecturesHistory.count, 1)

        batchPort.emit(.idle)
        await harness.waitUntil("batch idle reflected") {
            self.harness.state.batchImport == .idle
        }

        let gate = harness.enqueue(.success(.reviewed(Values.standardReview())), held: true)
        harness.send(.regulationDatasetsChanged)
        await harness.waitForWaiting(on: gate)
        harness.send(.batchImportRequested)
        XCTAssertEqual(batchPort.startedPrefecturesHistory.count, 1)
        gate?.open()
        await harness.waitForStatus(.loaded)
    }

    /// 責務: 中止・再試行・結果閉じが各状態ガードに従ってポートへ伝わることを確かめます。
    func testBatchCancelRetryAndDismissRespectPhaseGuards() async {
        harness.enqueue(.success(.noRegulationData), prefectureAvailability: .init(missingPrefectureCodes: [Self.tokyo]))
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)

        harness.send(.batchCancelRequested)
        harness.send(.batchRetryRequested)
        XCTAssertEqual(batchPort.cancelCallCount, 0)
        XCTAssertEqual(batchPort.retryCallCount, 0)

        batchPort.emit(
            SessionRoadRegulationBatchImportSnapshot(
                phase: .fetchingCatalog,
                targetPrefectures: [Self.tokyo],
                remainingPrefectures: [Self.tokyo]
            )
        )
        await harness.waitUntil("fetchingCatalog reflected") { self.harness.state.batchImport.isRunning }
        harness.send(.batchCancelRequested)
        XCTAssertEqual(batchPort.cancelCallCount, 1)

        batchPort.emit(
            SessionRoadRegulationBatchImportSnapshot(
                phase: .cancelling,
                targetPrefectures: [Self.tokyo],
                remainingPrefectures: [Self.tokyo]
            )
        )
        await harness.waitUntil("cancelling reflected") { self.harness.state.batchImport.phase == .cancelling }
        harness.send(.batchCancelRequested)
        XCTAssertEqual(batchPort.cancelCallCount, 1)

        batchPort.emit(
            SessionRoadRegulationBatchImportSnapshot(
                phase: .partiallyFailed(failedPrefecture: Self.tokyo, errorKey: "err.network"),
                targetPrefectures: [Self.tokyo],
                remainingPrefectures: [Self.tokyo]
            )
        )
        await harness.waitUntil("partiallyFailed reflected") { self.harness.state.batchImport.canRetry }
        harness.send(.batchRetryRequested)
        XCTAssertEqual(batchPort.retryCallCount, 1)

        harness.send(.batchResultDismissed)
        XCTAssertEqual(batchPort.dismissCallCount, 1)
    }

    /// 責務: 完了後の `.regulationDatasetsChanged` による自動再照合で進行状態が保持されつつ通過県状況が更新されることを確かめます。
    func testCompletedBatchFollowedByDatasetChangeReevaluatesAndPreservesBatchSnapshot() async {
        let initialAvailability = SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [Self.tokyo])
        harness.enqueue(.success(.noRegulationData), prefectureAvailability: initialAvailability)
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)

        let completed = SessionRoadRegulationBatchImportSnapshot(
            phase: .completed(completedCount: 1),
            targetPrefectures: [Self.tokyo],
            completedPrefectures: [Self.tokyo],
            overallProgress: 1.0
        )
        batchPort.emit(completed)
        await harness.waitUntil("completed reflected") {
            self.harness.state.batchImport == completed
        }

        let gate = harness.enqueue(.success(.reviewed(Values.standardReview())), prefectureAvailability: .empty, held: true)
        harness.send(.regulationDatasetsChanged)
        await harness.waitForWaiting(on: gate)

        XCTAssertEqual(harness.state.status, .evaluating)
        XCTAssertEqual(harness.state.batchImport, completed)

        gate?.open()
        await harness.waitForStatus(.loaded)

        XCTAssertEqual(harness.state.prefectureAvailability, .empty)
        XCTAssertEqual(harness.state.batchImport, completed)
        XCTAssertTrue(harness.state.shouldShowBatchImportCard)
        XCTAssertFalse(harness.state.canStartBatchImport)
    }

    /// 責務: 初回同期時に過去の `.completed` が残留していれば `.idle` にクリアされ、先頭重複ストリームは無視し新規完了は反映されることを確かめます。
    func testInitialSyncSanitizesStaleCompletedAndAllowsFreshCompletedInSameSession() async {
        let staleCompleted = SessionRoadRegulationBatchImportSnapshot(
            phase: .completed(completedCount: 2),
            targetPrefectures: [Self.tokyo, Self.kanagawa],
            completedPrefectures: [Self.tokyo, Self.kanagawa],
            overallProgress: 1.0
        )
        let localBatchPort = SessionRoadRegulationBatchImportPortFake(initialSnapshot: staleCompleted)
        localBatchPort.yieldsCurrentSnapshotOnObserve = false
        let localHarness = SessionRoadRegulationReviewModelHarness(batchImportPort: localBatchPort)
        defer { localHarness.openAllGates() }

        let availability = SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [Self.tokyo])
        localHarness.enqueue(.success(.noRegulationData), prefectureAvailability: availability)
        localHarness.sendReadiness(.ready(.onDevice))
        await localHarness.waitForStatus(.noRegulationData)

        XCTAssertEqual(localHarness.state.batchImport, .idle)
        XCTAssertEqual(localBatchPort.dismissCallCount, 1)
        XCTAssertTrue(localHarness.state.shouldShowBatchImportCard)

        // ストリーム先頭で直前に破棄した .completed と同値要素が届いても無視される
        localBatchPort.emit(staleCompleted)
        await localHarness.settle()
        XCTAssertEqual(localHarness.state.batchImport, .idle)

        // 同一セッションで新規に実行・完了した .completed はそのまま表示される
        let freshCompleted = SessionRoadRegulationBatchImportSnapshot(
            phase: .completed(completedCount: 1),
            targetPrefectures: [Self.tokyo],
            completedPrefectures: [Self.tokyo],
            overallProgress: 1.0
        )
        localBatchPort.emit(freshCompleted)
        await localHarness.waitUntil("fresh completed reflected") {
            localHarness.state.batchImport == freshCompleted
        }
        XCTAssertEqual(localHarness.state.batchImport, freshCompleted)
    }

    /// 責務: 別セッション切替時に過去の `.completed` はクリアされる一方、進行中や部分失敗の状態は維持されることを確かめます。
    func testSessionSwitchClearsCompletedButKeepsRunningAndPartiallyFailedSnapshots() async {
        harness.enqueue(.success(.noRegulationData))
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)

        let completed = SessionRoadRegulationBatchImportSnapshot(phase: .completed(completedCount: 1))
        batchPort.emit(completed)
        await harness.waitUntil("completed reflected") { self.harness.state.batchImport == completed }

        let secondSession = ConnectionSessionID()
        let secondAvailability = SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [Self.kanagawa])
        harness.enqueue(.success(.noRegulationData), prefectureAvailability: secondAvailability)
        harness.sendReadiness(.ready(.onDevice), session: secondSession)
        await harness.waitForStatus(.noRegulationData)

        XCTAssertEqual(harness.state.sessionID, secondSession)
        XCTAssertEqual(harness.state.batchImport, .idle)
        XCTAssertEqual(batchPort.dismissCallCount, 1)
        XCTAssertTrue(harness.state.shouldShowBatchImportCard)

        let running = SessionRoadRegulationBatchImportSnapshot(
            phase: .importing(prefecture: Self.kanagawa, detailKey: "step.importing"),
            targetPrefectures: [Self.kanagawa],
            remainingPrefectures: [Self.kanagawa]
        )
        batchPort.emit(running)
        await harness.waitUntil("running reflected") { self.harness.state.batchImport == running }

        let thirdSession = ConnectionSessionID()
        harness.enqueue(.success(.noRegulationData))
        harness.sendReadiness(.ready(.onDevice), session: thirdSession)
        await harness.waitForStatus(.noRegulationData)
        XCTAssertEqual(harness.state.batchImport, running)

        let failed = SessionRoadRegulationBatchImportSnapshot(
            phase: .partiallyFailed(failedPrefecture: Self.kanagawa, errorKey: "err.io"),
            targetPrefectures: [Self.kanagawa],
            remainingPrefectures: [Self.kanagawa]
        )
        batchPort.emit(failed)
        await harness.waitUntil("failed reflected") { self.harness.state.batchImport == failed }

        let fourthSession = ConnectionSessionID()
        harness.enqueue(.success(.noRegulationData))
        harness.sendReadiness(.ready(.onDevice), session: fourthSession)
        await harness.waitForStatus(.noRegulationData)
        XCTAssertEqual(harness.state.batchImport, failed)
    }

    /// 責務: `.accountIdentifierChanged`・`.sessionHidden`（一致時）・`.dismissed` で購読が停止し状態が初期化されることを確かめます。
    func testAccountChangeSessionHiddenAndDismissedStopBatchObservationAndResetState() async {
        harness.send(.accountIdentifierChanged("user-1"))
        harness.enqueue(.success(.noRegulationData), prefectureAvailability: .init(missingPrefectureCodes: [Self.tokyo]))
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)

        let otherID = ConnectionSessionID()
        harness.send(.sessionHidden(otherID))
        await harness.settle()
        XCTAssertEqual(harness.state.status, .noRegulationData)

        harness.send(.sessionHidden(harness.sessionID))
        await harness.waitUntil("stream terminated on sessionHidden") { self.batchPort.terminatedStreamCount == 1 }
        batchPort.emit(SessionRoadRegulationBatchImportSnapshot(phase: .fetchingCatalog))
        await harness.settle()
        XCTAssertEqual(harness.state, SessionRoadRegulationReviewState())

        harness.enqueue(.success(.noRegulationData))
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)
        XCTAssertEqual(batchPort.observeCallCount, 2)

        harness.send(.accountIdentifierChanged("user-2"))
        await harness.waitUntil("stream terminated on account change") { self.batchPort.terminatedStreamCount == 2 }
        XCTAssertEqual(harness.state, SessionRoadRegulationReviewState())

        harness.enqueue(.success(.noRegulationData))
        harness.sendReadiness(.ready(.onDevice))
        await harness.waitForStatus(.noRegulationData)
        XCTAssertEqual(batchPort.observeCallCount, 3)

        harness.send(.dismissed)
        await harness.waitUntil("stream terminated on dismissed") { self.batchPort.terminatedStreamCount == 3 }
        XCTAssertEqual(harness.state, SessionRoadRegulationReviewState())
    }

    /// 責務: `batchImportPort` が未接続(`nil`)の場合でもバッチ系 Action で失敗せず安全に無視されることを確かめます。
    func testBatchActionsAreSafeWhenBatchImportPortIsNil() async {
        let nilPortHarness = SessionRoadRegulationReviewModelHarness(batchImportPort: nil)
        defer { nilPortHarness.openAllGates() }

        let availability = SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [Self.tokyo])
        nilPortHarness.enqueue(.success(.noRegulationData), prefectureAvailability: availability)
        nilPortHarness.sendReadiness(.ready(.onDevice))
        await nilPortHarness.waitForStatus(.noRegulationData)

        nilPortHarness.send(.batchImportRequested)
        nilPortHarness.send(.batchRetryRequested)
        nilPortHarness.send(.batchCancelRequested)
        nilPortHarness.send(.batchResultDismissed)
        await nilPortHarness.settle()

        XCTAssertEqual(nilPortHarness.state.status, .noRegulationData)
        XCTAssertEqual(nilPortHarness.state.batchImport, .idle)
    }
}
