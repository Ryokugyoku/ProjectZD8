import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 選択済みセッション群に対する一括操作可否と確認用集計値の算出を検証します。
@MainActor
final class ConnectionHistoryBatchActionAvailabilityTests: XCTestCase {
    /// 未選択時はすべての操作が非活性かつ件数・集計値が0になることを検証します。
    ///
    /// 責務: 空入力で全フラグが `false`、全対象配列が空、全集計値が0になることを確認します。
    func testEmptySelectionDisablesAllActions() {
        let availability = ConnectionHistoryBatchActionAvailability(selectedSessions: [])

        XCTAssertFalse(availability.isBatchRunning)
        XCTAssertFalse(availability.canDelete)
        XCTAssertFalse(availability.canUpload)
        XCTAssertFalse(availability.canReleaseRawCache)
        XCTAssertFalse(availability.canReviewStop)
        XCTAssertTrue(availability.deletableSessions.isEmpty)
        XCTAssertTrue(availability.uploadableSessions.isEmpty)
        XCTAssertTrue(availability.releasableRawSessions.isEmpty)
        XCTAssertTrue(availability.stopReviewableSessions.isEmpty)
        XCTAssertEqual(availability.safeCount, 0)
        XCTAssertEqual(availability.warningCount, 0)
        XCTAssertEqual(availability.totalDeletionRecordCount, 0)
        XCTAssertEqual(availability.totalDeletionByteCount, 0)
        XCTAssertEqual(availability.totalRawRemovalRecordCount, 0)
        XCTAssertEqual(availability.totalRawRemovalByteCount, 0)
    }

    /// 記録中（`.connected`）および `endedAt == nil` のセッションが全操作から除外されることを検証します。
    ///
    /// 責務: 進行中セッションが選択配列へ混入しても削除・送信・容量解放・停止確認の対象外になることを確認します。
    func testConnectedAndUnendedSessionsAreExcludedFromAllOperations() {
        let connected = makeSession(endedAt: nil, endReason: nil, recordCount: 50, byteCount: 2_000)
        var unendedWithReason = makeSession(
            endedAt: nil,
            endReason: .connectionLost,
            recordCount: 30,
            byteCount: 1_000
        )
        unendedWithReason.endedAt = nil

        let availability = ConnectionHistoryBatchActionAvailability(
            selectedSessions: [connected, unendedWithReason],
            pendingLocationTrackSessionIDs: [connected.id, unendedWithReason.id]
        )

        XCTAssertFalse(availability.canDelete)
        XCTAssertFalse(availability.canUpload)
        XCTAssertFalse(availability.canReleaseRawCache)
        XCTAssertFalse(availability.canReviewStop)
        XCTAssertTrue(availability.deletableSessions.isEmpty)
        XCTAssertTrue(availability.uploadableSessions.isEmpty)
        XCTAssertTrue(availability.releasableRawSessions.isEmpty)
        XCTAssertTrue(availability.stopReviewableSessions.isEmpty)
    }

    /// 一括iCloud送信の対象判定（未送信・失敗・軌跡再送対象 vs 送信済み・除去済み）を検証します。
    ///
    /// 責務: `ConnectionHistorySessionActionPolicy.isEligibleForUpload` と軌跡未送信ID集合に従って対象が抽出されることを確認します。
    func testUploadableSessionsFollowsPolicyAndPendingLocationTracks() {
        let notUploaded = makeSession(localState: .available, cloudState: .notUploaded)
        let failed = makeSession(localState: .empty, cloudState: .failed)
        let uploadedWithPendingTrack = makeSession(
            localState: .removed,
            cloudState: .uploaded,
            manifestDigest: "digest"
        )
        let uploadedNoPending = makeSession(
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "digest"
        )
        let removedNotUploaded = makeSession(localState: .removed, cloudState: .notUploaded)

        let availability = ConnectionHistoryBatchActionAvailability(
            selectedSessions: [
                notUploaded,
                failed,
                uploadedWithPendingTrack,
                uploadedNoPending,
                removedNotUploaded
            ],
            pendingLocationTrackSessionIDs: [uploadedWithPendingTrack.id]
        )

        XCTAssertTrue(availability.canUpload)
        XCTAssertEqual(
            availability.uploadableSessions.map(\.id),
            [notUploaded.id, failed.id, uploadedWithPendingTrack.id]
        )
        XCTAssertEqual(availability.deletableSessions.count, 5)
    }

    /// 一括容量解放の `.safe` / `.requiresDataLossWarning` / `.unavailable` 分類と合算値を検証します。
    ///
    /// 責務: CloudKit保管証跡の有無に応じて安全対象と警告対象を分離し、解放不能セッションを集計から除外することを確認します。
    func testRawRemovalSeparatesSafeWarningAndUnavailable() {
        let safeSession = makeSession(
            recordCount: 100,
            byteCount: 4_000,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "sha256-ok"
        )
        let warningNotUploaded = makeSession(
            recordCount: 25,
            byteCount: 1_200,
            localState: .available,
            cloudState: .notUploaded
        )
        let warningEmptyDigest = makeSession(
            recordCount: 15,
            byteCount: 800,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: ""
        )
        let unavailableRemoved = makeSession(
            recordCount: 200,
            byteCount: 9_000,
            localState: .removed,
            cloudState: .uploaded,
            manifestDigest: "sha256-removed"
        )
        let unavailableZeroCount = makeSession(
            recordCount: 0,
            byteCount: 500,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "sha256-zero"
        )

        let availability = ConnectionHistoryBatchActionAvailability(
            selectedSessions: [
                safeSession,
                warningNotUploaded,
                warningEmptyDigest,
                unavailableRemoved,
                unavailableZeroCount
            ]
        )

        XCTAssertTrue(availability.canReleaseRawCache)
        XCTAssertEqual(availability.safeRawRemovalSessions.map(\.id), [safeSession.id])
        XCTAssertEqual(
            availability.warningRawRemovalSessions.map(\.id),
            [warningNotUploaded.id, warningEmptyDigest.id]
        )
        XCTAssertEqual(
            availability.releasableRawSessions.map(\.id),
            [safeSession.id, warningNotUploaded.id, warningEmptyDigest.id]
        )
        XCTAssertEqual(availability.safeCount, 1)
        XCTAssertEqual(availability.warningCount, 2)
        XCTAssertEqual(availability.totalRawRemovalRecordCount, 140)
        XCTAssertEqual(availability.totalRawRemovalByteCount, 6_000)
        XCTAssertEqual(availability.totalDeletionRecordCount, 340)
        XCTAssertEqual(availability.totalDeletionByteCount, 15_500)
    }

    /// 一括停止確認の対象が `needsStopReview == true` のセッションのみに限定されることを検証します。
    ///
    /// 責務: 未確認の応答停止・接続喪失のみが抽出され、確認済みや他終了理由が除外されることを確認します。
    func testStopReviewableSessionsFiltersNeedsStopReview() {
        let needsReviewNoResponse = makeSession(endReason: .vehicleNoResponse)
        let needsReviewLost = makeSession(endReason: .connectionLost)
        var alreadyReviewed = makeSession(endReason: .connectionLost)
        alreadyReviewed.stopReviewDecision = .userInitiated
        let normalUser = makeSession(endReason: .userDisconnected)
        let unexpected = makeSession(endReason: .unexpectedTermination)

        let availability = ConnectionHistoryBatchActionAvailability(
            selectedSessions: [
                needsReviewNoResponse,
                needsReviewLost,
                alreadyReviewed,
                normalUser,
                unexpected
            ]
        )

        XCTAssertTrue(availability.canReviewStop)
        XCTAssertEqual(
            availability.stopReviewableSessions.map(\.id),
            [needsReviewNoResponse.id, needsReviewLost.id]
        )
    }

    /// バッチ実行中フラグと負数Raw集計値に対する防御的クランプを検証します。
    ///
    /// 責務: `isBatchRunning == true` で全実行可否が `false` になり、負数の件数・容量が0に丸められることを確認します。
    func testRunningFlagDisablesActionsAndClampsNegativeTotals() {
        let negativeSummarySession = makeSession(
            endReason: .connectionLost,
            recordCount: -10,
            byteCount: -500,
            localState: .available,
            cloudState: .uploaded,
            manifestDigest: "digest"
        )

        let availability = ConnectionHistoryBatchActionAvailability(
            selectedSessions: [negativeSummarySession],
            isBatchRunning: true
        )

        XCTAssertTrue(availability.isBatchRunning)
        XCTAssertFalse(availability.canDelete)
        XCTAssertFalse(availability.canUpload)
        XCTAssertFalse(availability.canReleaseRawCache)
        XCTAssertFalse(availability.canReviewStop)
        XCTAssertEqual(availability.deletableSessions.count, 1)
        XCTAssertEqual(availability.stopReviewableSessions.count, 1)
        XCTAssertEqual(availability.totalDeletionRecordCount, 0)
        XCTAssertEqual(availability.totalDeletionByteCount, 0)
    }

    /// 検証用の接続セッションを生成します。
    ///
    /// 責務: 終了日時・終了理由・Raw保管状態を任意に設定したテストセッションを返します。
    private func makeSession(
        endedAt: Date? = Date(timeIntervalSince1970: 200),
        endReason: ConnectionSessionEndReason? = .userDisconnected,
        recordCount: Int64 = 10,
        byteCount: Int64 = 1_024,
        localState: ConnectionSessionLocalRawState = .available,
        cloudState: ConnectionSessionCloudSyncState = .notUploaded,
        manifestDigest: String? = nil
    ) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account-1",
            startedAt: Date(timeIntervalSince1970: 100)
        )
        session.endedAt = endedAt
        session.endReason = endReason
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: recordCount,
            byteCount: byteCount,
            localState: localState,
            cloudState: cloudState,
            manifestDigest: manifestDigest,
            macImportReceipt: nil
        )
        return session
    }
}
