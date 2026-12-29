import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionRoadRegulationBatchImportSnapshot` と `Phase` の進行判定・境界値を検証します。
final class SessionRoadRegulationBatchImportSnapshotTests: XCTestCase {
    private static let tokyo = RoadRegulationTestValues.prefecture(13)
    private static let kanagawa = RoadRegulationTestValues.prefecture(14)

    /// 責務: 初期状態 `.idle` の各プロパティが期待どおりの待機値であることを確かめます。
    func testIdleSnapshotDefaults() {
        let snapshot = SessionRoadRegulationBatchImportSnapshot.idle

        XCTAssertEqual(snapshot.phase, .idle)
        XCTAssertFalse(snapshot.isRunning)
        XCTAssertFalse(snapshot.isActive)
        XCTAssertFalse(snapshot.phase.isPartiallyFailed)
        XCTAssertEqual(snapshot.totalCount, 0)
        XCTAssertEqual(snapshot.completedCount, 0)
        XCTAssertEqual(snapshot.currentStepNumber, 0)
        XCTAssertNil(snapshot.currentPrefecture)
        XCTAssertNil(snapshot.currentDetailKey)
        XCTAssertNil(snapshot.failedPrefecture)
        XCTAssertNil(snapshot.failureErrorKey)
        XCTAssertFalse(snapshot.canRetry)
        XCTAssertFalse(snapshot.hasPartialSuccess)
        XCTAssertEqual(snapshot.overallProgress, 0)
    }

    /// 責務: `Phase.isRunning` / `isActive` / `isPartiallyFailed` が全ケースで正しく判定されることを確かめます。
    func testPhaseStateFlagsAcrossAllCases() {
        let runningPhases: [SessionRoadRegulationBatchImportSnapshot.Phase] = [
            .fetchingCatalog,
            .importing(prefecture: Self.tokyo, detailKey: "detail.key"),
        ]
        for phase in runningPhases {
            XCTAssertTrue(phase.isRunning, "\(phase)")
            XCTAssertTrue(phase.isActive, "\(phase)")
            XCTAssertFalse(phase.isPartiallyFailed, "\(phase)")
        }

        XCTAssertFalse(SessionRoadRegulationBatchImportSnapshot.Phase.cancelling.isRunning)
        XCTAssertTrue(SessionRoadRegulationBatchImportSnapshot.Phase.cancelling.isActive)
        XCTAssertFalse(SessionRoadRegulationBatchImportSnapshot.Phase.cancelling.isPartiallyFailed)

        let failed = SessionRoadRegulationBatchImportSnapshot.Phase.partiallyFailed(
            failedPrefecture: Self.tokyo,
            errorKey: "error.key"
        )
        XCTAssertFalse(failed.isRunning)
        XCTAssertFalse(failed.isActive)
        XCTAssertTrue(failed.isPartiallyFailed)

        let inactivePhases: [SessionRoadRegulationBatchImportSnapshot.Phase] = [.idle, .completed(completedCount: 2)]
        for phase in inactivePhases {
            XCTAssertFalse(phase.isRunning, "\(phase)")
            XCTAssertFalse(phase.isActive, "\(phase)")
            XCTAssertFalse(phase.isPartiallyFailed, "\(phase)")
        }
    }

    /// 責務: 取り込み中スナップショットの件数・現在県・段階キー・ステップ番号計算を確かめます。
    func testImportingSnapshotAccessorsAndStepNumberBoundaries() {
        let stepOne = SessionRoadRegulationBatchImportSnapshot(
            phase: .importing(prefecture: Self.tokyo, detailKey: "step.downloading"),
            targetPrefectures: [Self.tokyo, Self.kanagawa],
            completedPrefectures: [],
            remainingPrefectures: [Self.tokyo, Self.kanagawa],
            overallProgress: 0.25
        )
        XCTAssertTrue(stepOne.isRunning)
        XCTAssertTrue(stepOne.isActive)
        XCTAssertEqual(stepOne.totalCount, 2)
        XCTAssertEqual(stepOne.completedCount, 0)
        XCTAssertEqual(stepOne.currentStepNumber, 1)
        XCTAssertEqual(stepOne.currentPrefecture, Self.tokyo)
        XCTAssertEqual(stepOne.currentDetailKey, "step.downloading")
        XCTAssertFalse(stepOne.hasPartialSuccess)

        let clampedStep = SessionRoadRegulationBatchImportSnapshot(
            phase: .fetchingCatalog,
            targetPrefectures: [Self.tokyo, Self.kanagawa],
            completedPrefectures: [Self.tokyo, Self.kanagawa],
            remainingPrefectures: [],
            overallProgress: 1.0
        )
        XCTAssertEqual(clampedStep.currentStepNumber, 2)
        XCTAssertNil(clampedStep.currentPrefecture)
        XCTAssertNil(clampedStep.currentDetailKey)
        XCTAssertTrue(clampedStep.hasPartialSuccess)

        let emptyTargetsRunning = SessionRoadRegulationBatchImportSnapshot(phase: .fetchingCatalog)
        XCTAssertEqual(emptyTargetsRunning.currentStepNumber, 0)
    }

    /// 責務: 部分失敗時に失敗県・エラーキー・再試行可否・部分成功保持が正しく判定されることを確かめます。
    func testPartiallyFailedSnapshotRetryAndErrorAccessors() {
        let retryable = SessionRoadRegulationBatchImportSnapshot(
            phase: .partiallyFailed(failedPrefecture: Self.kanagawa, errorKey: "error.network"),
            targetPrefectures: [Self.tokyo, Self.kanagawa],
            completedPrefectures: [Self.tokyo],
            remainingPrefectures: [Self.kanagawa],
            overallProgress: 0.5
        )
        XCTAssertEqual(retryable.failedPrefecture, Self.kanagawa)
        XCTAssertEqual(retryable.failureErrorKey, "error.network")
        XCTAssertTrue(retryable.canRetry)
        XCTAssertTrue(retryable.hasPartialSuccess)
        XCTAssertEqual(retryable.currentStepNumber, 0)

        let catalogFailureWithoutRemaining = SessionRoadRegulationBatchImportSnapshot(
            phase: .partiallyFailed(failedPrefecture: nil, errorKey: "error.catalog"),
            targetPrefectures: [Self.tokyo],
            completedPrefectures: [],
            remainingPrefectures: []
        )
        XCTAssertNil(catalogFailureWithoutRemaining.failedPrefecture)
        XCTAssertEqual(catalogFailureWithoutRemaining.failureErrorKey, "error.catalog")
        XCTAssertFalse(catalogFailureWithoutRemaining.canRetry)
        XCTAssertFalse(catalogFailureWithoutRemaining.hasPartialSuccess)
    }

    /// 責務: 失敗停止以外では残余県があっても `canRetry` が `false` であることを確かめます。
    func testCanRetryIsFalseWhenPhaseIsNotPartiallyFailed() {
        let cancelling = SessionRoadRegulationBatchImportSnapshot(
            phase: .cancelling,
            targetPrefectures: [Self.tokyo],
            remainingPrefectures: [Self.tokyo]
        )
        XCTAssertFalse(cancelling.canRetry)
        XCTAssertTrue(cancelling.isActive)
        XCTAssertFalse(cancelling.isRunning)
    }
}
