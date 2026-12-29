import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionRoadRegulationReviewState` の案内カード表示判定・一括取得開始可否・純粋状態遷移メソッドを検証します。
final class SessionRoadRegulationReviewStateTests: XCTestCase {
    private static let tokyo = RoadRegulationTestValues.prefecture(13)
    private static let kanagawa = RoadRegulationTestValues.prefecture(14)

    /// 責務: `.loaded` と `.noRegulationData` でのみ、案内対象県または非 `.idle` バッチ状態がある時にカード表示が有効になることを確かめます。
    func testShouldShowBatchImportCardAcrossStatusesAndConditions() {
        let actionable = SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [Self.tokyo])
        let activeBatch = SessionRoadRegulationBatchImportSnapshot(phase: .importing(prefecture: Self.tokyo, detailKey: "k"))
        let completedBatch = SessionRoadRegulationBatchImportSnapshot(phase: .completed(completedCount: 1))

        let allowedStatuses: [SessionRoadRegulationReviewStatus] = [.loaded, .noRegulationData]
        for status in allowedStatuses {
            XCTAssertTrue(
                SessionRoadRegulationReviewState(status: status, prefectureAvailability: actionable).shouldShowBatchImportCard,
                "\(status) + actionable"
            )
            XCTAssertTrue(
                SessionRoadRegulationReviewState(status: status, batchImport: completedBatch).shouldShowBatchImportCard,
                "\(status) + non-idle batch"
            )
            XCTAssertFalse(
                SessionRoadRegulationReviewState(status: status).shouldShowBatchImportCard,
                "\(status) + empty & idle"
            )
        }

        let hiddenStatuses: [SessionRoadRegulationReviewStatus] = [
            .idle, .waitingForRoute, .routeUnavailable, .waitingForRawLog, .evaluating, .noTrack, .failed,
        ]
        for status in hiddenStatuses {
            let state = SessionRoadRegulationReviewState(
                status: status,
                prefectureAvailability: actionable,
                batchImport: activeBatch
            )
            XCTAssertFalse(state.shouldShowBatchImportCard, "\(status) では表示しない")
        }
    }

    /// 責務: `canStartBatchImport` が表示段階・案内対象県有無・一括取得のアクティブ状態に応じて正しく判定されることを確かめます。
    func testCanStartBatchImportGuardsStatusAvailabilityAndActivePhases() {
        let actionable = SessionRoadRegulationPrefectureAvailability(outdatedPrefectureCodes: [Self.kanagawa])
        let retryablePhases: [SessionRoadRegulationBatchImportSnapshot.Phase] = [
            .idle,
            .partiallyFailed(failedPrefecture: Self.tokyo, errorKey: "err"),
            .completed(completedCount: 1),
        ]
        for status in [SessionRoadRegulationReviewStatus.loaded, .noRegulationData] {
            for phase in retryablePhases {
                let state = SessionRoadRegulationReviewState(
                    status: status,
                    prefectureAvailability: actionable,
                    batchImport: SessionRoadRegulationBatchImportSnapshot(phase: phase)
                )
                XCTAssertTrue(state.canStartBatchImport, "\(status) / \(phase)")
            }
        }

        let blockingPhases: [SessionRoadRegulationBatchImportSnapshot.Phase] = [
            .fetchingCatalog,
            .importing(prefecture: Self.tokyo, detailKey: "d"),
            .cancelling,
        ]
        for phase in blockingPhases {
            let state = SessionRoadRegulationReviewState(
                status: .loaded,
                prefectureAvailability: actionable,
                batchImport: SessionRoadRegulationBatchImportSnapshot(phase: phase)
            )
            XCTAssertFalse(state.canStartBatchImport, "\(phase) 中は開始不可")
        }

        XCTAssertFalse(SessionRoadRegulationReviewState(status: .loaded).canStartBatchImport)
        XCTAssertFalse(
            SessionRoadRegulationReviewState(status: .evaluating, prefectureAvailability: actionable).canStartBatchImport
        )
    }

    /// 責務: `clearForStatus` がセッション ID・絞り込み・一括取得状態を保持し、それ以外の表示内容を初期化することを確かめます。
    func testClearForStatusKeepsSessionFilterAndBatchImportWhileClearingContent() {
        let sessionID = ConnectionSessionID()
        let batch = SessionRoadRegulationBatchImportSnapshot(
            phase: .importing(prefecture: Self.tokyo, detailKey: "d"),
            targetPrefectures: [Self.tokyo]
        )
        var state = SessionRoadRegulationReviewState(
            sessionID: sessionID,
            status: .loaded,
            summaries: [SessionRoadRegulationReviewKindSummary(kind: .speedLimit, titleKey: "k", total: 1, counts: [])],
            sections: [
                SessionRoadRegulationReviewSection(
                    kind: .speedLimit,
                    titleKey: "k",
                    totalCount: 4,
                    rows: SessionRoadRegulationReviewModelTestValues.standardRows,
                    emptyMessageKey: nil
                ),
            ],
            notices: [.outsideData],
            attribution: SessionRoadRegulationReviewAttribution(
                datasetTexts: ["a"],
                usedOnText: "u",
                sourceURL: SessionRoadRegulationReviewModelTestValues.sourceURL
            ),
            filter: .all,
            selectedRowID: 2,
            overlays: SessionRoadRegulationReviewModelTestValues.standardOverlays(),
            prefectureAvailability: SessionRoadRegulationPrefectureAvailability(missingPrefectureCodes: [Self.tokyo]),
            batchImport: batch
        )

        state.clearForStatus(.evaluating)

        XCTAssertEqual(state.sessionID, sessionID)
        XCTAssertEqual(state.status, .evaluating)
        XCTAssertEqual(state.filter, .all)
        XCTAssertEqual(state.batchImport, batch)
        XCTAssertTrue(state.summaries.isEmpty)
        XCTAssertTrue(state.sections.isEmpty)
        XCTAssertTrue(state.notices.isEmpty)
        XCTAssertEqual(state.attribution, .empty)
        XCTAssertNil(state.selectedRowID)
        XCTAssertTrue(state.overlays.isEmpty)
        XCTAssertEqual(state.prefectureAvailability, .empty)
    }

    /// 責務: `applyLoadedContent` が一覧・重ね合わせ・通過県状況を反映し、選択を解除して `.loaded` にすることを確かめます。
    func testApplyLoadedContentUpdatesFieldsAndClearsSelectedRow() {
        let availability = SessionRoadRegulationPrefectureAvailability(
            missingPrefectureCodes: [Self.kanagawa],
            outdatedPrefectureCodes: [Self.tokyo]
        )
        let content = SessionRoadRegulationReviewContent(
            rows: SessionRoadRegulationReviewModelTestValues.standardRows,
            summaries: [SessionRoadRegulationReviewKindSummary(kind: .speedLimit, titleKey: "k", total: 2, counts: [])],
            notices: [.outsideData],
            attribution: SessionRoadRegulationReviewAttribution(
                datasetTexts: ["Tokyo"],
                usedOnText: "2026-10-01",
                sourceURL: SessionRoadRegulationReviewModelTestValues.sourceURL
            )
        )
        let sections = [
            SessionRoadRegulationReviewSection(
                kind: .speedLimit,
                titleKey: "k",
                totalCount: 4,
                rows: content.rows,
                emptyMessageKey: nil
            ),
        ]
        let overlays = SessionRoadRegulationReviewModelTestValues.standardOverlays()
        var state = SessionRoadRegulationReviewState(status: .evaluating, selectedRowID: 99)

        state.applyLoadedContent(content, sections: sections, overlays: overlays, availability: availability)

        XCTAssertEqual(state.status, .loaded)
        XCTAssertNil(state.selectedRowID)
        XCTAssertEqual(state.summaries, content.summaries)
        XCTAssertEqual(state.notices, content.notices)
        XCTAssertEqual(state.attribution, content.attribution)
        XCTAssertEqual(state.sections, sections)
        XCTAssertEqual(state.overlays, overlays)
        XCTAssertEqual(state.prefectureAvailability, availability)
    }
}
