import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain
import ZD8DomainTestSupport

/// `AnalysisRoadRegulationSummaryAdapter` のセッション単位キャッシュ・データセット更新無効化・`.removed` 除外を検証します。
@MainActor
final class AnalysisRoadRegulationSummaryAdapterTests: XCTestCase {
    private typealias Fixtures = RoadRegulationSessionReviewMapperFixtures

    /// 同一指紋・同一データセットでキャッシュヒットし、データセット変更時・指紋変更時のみ再評価されること、
    /// および `.removed` セッションが除外されることを検証します。
    ///
    /// 責務: C4 要件の交通規制横断コスト最適化と `.removed` 除外が正しく機能することを確認します。
    func testCacheHitDatasetInvalidationAndRemovedSessionExclusion() async throws {
        var currentDatasets = [RoadRegulationTestValues.dataset(RoadRegulationTestValues.prefecture(13), stamp: "202601010000")]
        var evaluateCalls: [ConnectionSessionID] = []

        let sAvailable = makeSession(localState: .available, recordCount: 10)
        let sRemoved = makeSession(localState: .removed, recordCount: 10)
        let sNoTrack = makeSession(localState: .available, recordCount: 5)

        let adapter = AnalysisRoadRegulationSummaryAdapter(
            evaluate: { sessionID in
                evaluateCalls.append(sessionID)
                if sessionID == sNoTrack.id {
                    return .noTrack
                }
                return .evaluated(Self.makeSampleReport())
            },
            listActiveDatasets: { currentDatasets }
        )

        // 1 回目: sAvailable と sNoTrack のみ評価され、sRemoved は除外
        let first = try await adapter.summarize(sessions: [sAvailable, sRemoved, sNoTrack])
        XCTAssertTrue(first.hasActiveDatasets)
        XCTAssertEqual(first.evaluatedSessionCount, 1)
        XCTAssertEqual(first.excludedRemovedSessionCount, 1)
        XCTAssertEqual(first.noTrackSessionCount, 1)
        XCTAssertEqual(first.speedLimitCompliantCount, 2)
        XCTAssertEqual(first.speedLimitExceededCount, 1)
        XCTAssertEqual(first.stopCompliantCount, 1)
        XCTAssertEqual(first.stopNotStoppedCount, 1)
        XCTAssertEqual(first.stopComplianceRate, 0.5)
        XCTAssertEqual(first.oneWayTotalCount, 3)
        XCTAssertEqual(first.oneWayCompliantCount, 1)
        XCTAssertEqual(first.oneWayPossibleIssueCount, 1)
        XCTAssertEqual(first.slowDownTotalCount, 1)
        XCTAssertEqual(evaluateCalls, [sAvailable.id, sNoTrack.id])

        // 2 回目: 同一セッション・同一データセット → キャッシュヒットで evaluate 呼ばれない
        evaluateCalls.removeAll()
        let second = try await adapter.summarize(sessions: [sAvailable, sRemoved, sNoTrack])
        XCTAssertEqual(second, first)
        XCTAssertTrue(evaluateCalls.isEmpty)

        // 3 回目: データセット版が変更 → キャッシュ無効化され再評価される
        currentDatasets = [RoadRegulationTestValues.dataset(RoadRegulationTestValues.prefecture(13), stamp: "202602010000")]
        _ = try await adapter.summarize(sessions: [sAvailable, sRemoved])
        XCTAssertEqual(evaluateCalls, [sAvailable.id])

        // 4 回目: セッションの rawRecordCount が変化（指紋不一致） → 再評価される
        evaluateCalls.removeAll()
        var updatedAvailable = sAvailable
        updatedAvailable.rawLogSummary.recordCount = 20
        _ = try await adapter.summarize(sessions: [updatedAvailable])
        XCTAssertEqual(evaluateCalls, [sAvailable.id])

        // 5 回目: 有効データセットが 0 件 → 評価せず noRegulationData + excludedRemoved を返す
        evaluateCalls.removeAll()
        currentDatasets = []
        let emptyDatasetResult = try await adapter.summarize(sessions: [sAvailable, sRemoved])
        XCTAssertFalse(emptyDatasetResult.hasActiveDatasets)
        XCTAssertEqual(emptyDatasetResult.noRegulationDataSessionCount, 1)
        XCTAssertEqual(emptyDatasetResult.excludedRemovedSessionCount, 1)
        XCTAssertTrue(evaluateCalls.isEmpty)
    }

    /// 未終了・`.empty` セッションの `evaluate` 非呼出し `.noTrack` ガード、`.noRegulationData` 応答、
    /// およびタスクキャンセル時の `CancellationError` 伝播を検証します。
    func testAdapterGuardsNoTrackNoRegulationDataAndCancellation() async throws {
        let datasets = [RoadRegulationTestValues.dataset(RoadRegulationTestValues.prefecture(13), stamp: "202603010000")]
        var evaluateCalls: [ConnectionSessionID] = []

        var ongoing = makeSession(localState: .available, recordCount: 10)
        ongoing.endedAt = nil
        let empty = makeSession(localState: .empty, recordCount: 0)
        let noReg = makeSession(localState: .available, recordCount: 12)

        let adapter = AnalysisRoadRegulationSummaryAdapter(
            evaluate: { sessionID in
                evaluateCalls.append(sessionID)
                return .noRegulationData
            },
            listActiveDatasets: { datasets }
        )

        let summary = try await adapter.summarize(sessions: [ongoing, empty, noReg])
        XCTAssertEqual(evaluateCalls, [noReg.id])
        XCTAssertEqual(summary.noTrackSessionCount, 2)
        XCTAssertEqual(summary.noRegulationDataSessionCount, 1)
        XCTAssertNil(summary.stopComplianceRate)

        let cancelledTask = Task {
            try await withTaskCancellationHandler {
                try await Task.sleep(nanoseconds: 5_000_000_000)
            } onCancel: {}
        }
        cancelledTask.cancel()
        _ = try? await cancelledTask.value

        let checkCancelTask = Task {
            try await adapter.summarize(sessions: [noReg])
        }
        checkCancelTask.cancel()
        do {
            _ = try await checkCancelTask.value
            XCTFail("キャンセル時は CancellationError を伝播すべきです")
        } catch is CancellationError {}
    }

    private func makeSession(localState: ConnectionSessionLocalRawState, recordCount: Int64) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "road-reg-account",
            startedAt: Date(timeIntervalSince1970: 1_000)
        )
        session.endedAt = Date(timeIntervalSince1970: 1_200)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: 1_024,
            localState: localState,
            cloudState: .uploaded,
            manifestDigest: nil,
            macImportReceipt: nil
        )
        return session
    }

    private static func makeSampleReport() -> SessionRoadRegulationReport {
        let traversal = Fixtures.speedLimitTraversal(from: 0, to: 10, sequences: 0...10)
        let stopPassage = RoadRegulationJudgementFixtures.stopPassage(startedAt: 6, reachedAt: 9)
        let speedJudgements = [
            SpeedLimitJudgement(traversal: traversal, limitKph: 40, verdict: .withinLimit(maxKph: 38)),
            SpeedLimitJudgement(traversal: traversal, limitKph: 40, verdict: .withinLimit(maxKph: 39)),
            SpeedLimitJudgement(traversal: traversal, limitKph: 40, verdict: .exceeded(maxKph: 52, exceededSeconds: 4))
        ]
        let stopJudgements = [
            StopJudgement(passage: stopPassage, verdict: .stopped),
            StopJudgement(passage: stopPassage, verdict: .notStopped(minimumKph: 15))
        ]
        let oneWayTraversal = Fixtures.oneWayTraversal(from: 10, to: 20, sequences: 10...20)
        let slowDownTraversal = Fixtures.slowDownTraversal(from: 20, to: 30, sequences: 20...30)
        let oneWayJudgements = [
            OneWayJudgement(traversal: oneWayTraversal, verdict: .followedDirection),
            OneWayJudgement(traversal: oneWayTraversal, verdict: .possibleWrongWay(distanceMeters: 25)),
            OneWayJudgement(traversal: oneWayTraversal, verdict: .undeterminable(.coarseGeometry))
        ]
        let slowDownJudgements = [
            SlowDownJudgement(traversal: slowDownTraversal, verdict: .observed(maxKph: 15, referenceKph: 20))
        ]
        return Fixtures.report(
            speedLimit: speedJudgements,
            stops: stopJudgements,
            oneWay: oneWayJudgements,
            slowDown: slowDownJudgements,
            hasVehicleSpeed: true
        )
    }
}
