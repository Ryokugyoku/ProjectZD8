import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SynchronizeConnectionSessionsUseCase` における走行KPIの再公開・救済・4引数CAS競合保護（V-1 / M-1）を検証します。
@MainActor
final class SynchronizeConnectionSessionsDrivingKPITests: XCTestCase {
    private static let account = "account"

    /// `drivingKPI` のみ更新されたセッションが再公開＋4引数CAS解除され、旧版無フラグ時は救済再公開、未アップロード時はスキップされることを検証します。
    ///
    /// 責務: `publishLocalMetadata` のKPI単独更新再公開・`isPendingPublish` 有無に応じたCAS制御・`remoteManifestDigests` ガードを確認します。
    func testPublishLocalMetadataRepublishesDrivingKPIOnlyUpdatesRescuesUnflaggedAndSkipsUnuploaded() async throws {
        let kpi1 = ConnectionSessionDrivingKPI(
            maxRPM: 6_900,
            maxSpeedKilometersPerHour: 112,
            maxOilTemperatureCelsius: 118,
            maxCoolantTemperatureCelsius: -12,
            computedAt: Date(timeIntervalSince1970: 2_000)
        )
        let kpi2 = ConnectionSessionDrivingKPI(
            maxRPM: 5_400,
            computedAt: Date(timeIntervalSince1970: 2_500)
        )

        let flaggedLocal = makeEndedSession(
            cloudState: .uploaded,
            manifestDigest: "m-flagged",
            drivingKPI: kpi1
        )
        var flaggedRemote = flaggedLocal
        flaggedRemote.drivingKPI = nil

        let legacyUnflaggedLocal = makeEndedSession(
            cloudState: .uploaded,
            manifestDigest: "m-legacy",
            drivingKPI: kpi2
        )
        var legacyRemote = legacyUnflaggedLocal
        legacyRemote.drivingKPI = nil

        let unuploadedLocal = makeEndedSession(
            cloudState: .notUploaded,
            manifestDigest: nil,
            drivingKPI: kpi1
        )

        let localFake = StopReviewSyncLocalFake(
            sessions: [flaggedLocal, legacyUnflaggedLocal, unuploadedLocal],
            pendingPublishIDs: [flaggedLocal.id, unuploadedLocal.id]
        )
        let transferFake = StopReviewSyncTransferFake()
        transferFake.manifestDigests = [
            flaggedLocal.id: "m-flagged",
            legacyUnflaggedLocal.id: "m-legacy"
        ]
        transferFake.remoteMetadata = [
            ConnectionSessionCloudMetadata(session: flaggedRemote, manifestDigest: "m-flagged"),
            ConnectionSessionCloudMetadata(session: legacyRemote, manifestDigest: "m-legacy")
        ]

        let useCase = makeUseCase(local: localFake, transfer: transferFake)
        try await useCase.execute(accountIdentifier: Self.account, uploadsPendingSessions: false)

        let publishedByID = Dictionary(
            uniqueKeysWithValues: transferFake.publishedMetadata.map { ($0.session.id, $0.session) }
        )
        XCTAssertEqual(Set(publishedByID.keys), [flaggedLocal.id, legacyUnflaggedLocal.id])
        XCTAssertEqual(publishedByID[flaggedLocal.id]?.drivingKPI, kpi1)
        XCTAssertEqual(publishedByID[legacyUnflaggedLocal.id]?.drivingKPI, kpi2)
        XCTAssertNil(publishedByID[unuploadedLocal.id])

        XCTAssertEqual(localFake.clearPendingCalls.count, 1)
        XCTAssertEqual(localFake.clearPendingCalls.first?.sessionID, flaggedLocal.id)
        XCTAssertEqual(localFake.clearPendingCalls.first?.expectedDrivingKPIComputedAt, kpi1.computedAt)
        XCTAssertFalse(localFake.pendingPublishIDs.contains(flaggedLocal.id))
        XCTAssertTrue(localFake.pendingPublishIDs.contains(unuploadedLocal.id))
    }

    /// `shouldPublishDrivingKPI` が4指標それぞれのリモート欠落を検知し、同等時は再公開をスキップしてCASのみ解除することを検証します。
    ///
    /// 責務: 4指標すべての欠落比較条件と、不要なCloudKitメタデータ再公開の抑止を確認します。
    func testShouldPublishDrivingKPICoversAllFourMetricsAndSkipsRedundantPublish() async throws {
        let useCase = makeUseCase(local: StopReviewSyncLocalFake(sessions: []), transfer: StopReviewSyncTransferFake())
        let computedAt = Date(timeIntervalSince1970: 3_000)
        let fullKPI = ConnectionSessionDrivingKPI(
            maxRPM: 7_000,
            maxSpeedKilometersPerHour: 120,
            maxOilTemperatureCelsius: 115,
            maxCoolantTemperatureCelsius: 95,
            computedAt: computedAt
        )
        let localSession = makeEndedSession(cloudState: .uploaded, manifestDigest: "m-1", drivingKPI: fullKPI)

        var localWithoutKPI = localSession
        localWithoutKPI.drivingKPI = nil
        XCTAssertFalse(useCase.shouldPublishDrivingKPI(local: localWithoutKPI, remote: localSession))

        var remoteWithoutKPI = localSession
        remoteWithoutKPI.drivingKPI = nil
        XCTAssertTrue(useCase.shouldPublishDrivingKPI(local: localSession, remote: remoteWithoutKPI))

        let missingVariants: [ConnectionSessionDrivingKPI] = [
            ConnectionSessionDrivingKPI(
                maxRPM: nil,
                maxSpeedKilometersPerHour: 120,
                maxOilTemperatureCelsius: 115,
                maxCoolantTemperatureCelsius: 95,
                computedAt: computedAt
            ),
            ConnectionSessionDrivingKPI(
                maxRPM: 7_000,
                maxSpeedKilometersPerHour: nil,
                maxOilTemperatureCelsius: 115,
                maxCoolantTemperatureCelsius: 95,
                computedAt: computedAt
            ),
            ConnectionSessionDrivingKPI(
                maxRPM: 7_000,
                maxSpeedKilometersPerHour: 120,
                maxOilTemperatureCelsius: nil,
                maxCoolantTemperatureCelsius: 95,
                computedAt: computedAt
            ),
            ConnectionSessionDrivingKPI(
                maxRPM: 7_000,
                maxSpeedKilometersPerHour: 120,
                maxOilTemperatureCelsius: 115,
                maxCoolantTemperatureCelsius: nil,
                computedAt: computedAt
            )
        ]
        for variant in missingVariants {
            var remoteMissing = localSession
            remoteMissing.drivingKPI = variant
            XCTAssertTrue(useCase.shouldPublishDrivingKPI(local: localSession, remote: remoteMissing))
        }
        XCTAssertFalse(useCase.shouldPublishDrivingKPI(local: localSession, remote: localSession))

        let localFake = StopReviewSyncLocalFake(sessions: [localSession], pendingPublishIDs: [localSession.id])
        let transferFake = StopReviewSyncTransferFake()
        transferFake.manifestDigests = [localSession.id: "m-1"]
        transferFake.remoteMetadata = [ConnectionSessionCloudMetadata(session: localSession, manifestDigest: "m-1")]
        try await makeUseCase(local: localFake, transfer: transferFake).execute(
            accountIdentifier: Self.account,
            uploadsPendingSessions: false
        )

        XCTAssertTrue(transferFake.publishedMetadata.isEmpty)
        XCTAssertEqual(localFake.clearPendingCalls.count, 1)
        XCTAssertEqual(localFake.clearPendingCalls.first?.expectedDrivingKPIComputedAt, computedAt)
        XCTAssertFalse(localFake.pendingPublishIDs.contains(localSession.id))
    }

    /// `uploadSession` 実行中に `saveDrivingKPI` が割り込んだ場合、4引数CASがフラグを維持し次回同期でKPIを確実に伝播することを検証します。
    ///
    /// 責務: M-1 で特定された初回アップロード中のロストアップデートを4引数CASが防止することを確認します。
    func testUploadSessionInFlightDrivingKPIComputationPreservesPendingFlagAndPublishesOnNextSync() async throws {
        let local = makeEndedSession(
            cloudState: .notUploaded,
            manifestDigest: nil,
            drivingKPI: nil
        )
        let computedKPI = ConnectionSessionDrivingKPI(
            maxRPM: 7_300,
            maxSpeedKilometersPerHour: 130,
            maxOilTemperatureCelsius: 121,
            maxCoolantTemperatureCelsius: 101,
            computedAt: Date(timeIntervalSince1970: 4_000)
        )
        let localFake = StopReviewSyncLocalFake(sessions: [local], pendingPublishIDs: [])
        let transferFake = StopReviewSyncTransferFake()
        transferFake.onPublishMetadata = { published in
            guard published.session.drivingKPI == nil,
                  let index = localFake.storedSessions.firstIndex(where: { $0.id == local.id }) else {
                return
            }
            localFake.storedSessions[index].drivingKPI = computedKPI
            localFake.pendingPublishIDs.insert(local.id)
        }

        let useCase = makeUseCase(local: localFake, transfer: transferFake)
        try await useCase.upload(sessionID: local.id, accountIdentifier: Self.account)

        XCTAssertEqual(transferFake.publishedMetadata.count, 1)
        XCTAssertNil(transferFake.publishedMetadata.first?.session.drivingKPI)
        XCTAssertEqual(localFake.clearPendingCalls.count, 1)
        XCTAssertNil(localFake.clearPendingCalls.first?.expectedDrivingKPIComputedAt)
        XCTAssertTrue(localFake.pendingPublishIDs.contains(local.id))

        // 次回同期で4引数CASにより保護された再公開待ちセッションが確実にKPIをCloudKitへ伝播・CAS解除する
        try await useCase.execute(accountIdentifier: Self.account, uploadsPendingSessions: false)

        XCTAssertEqual(transferFake.publishedMetadata.count, 2)
        XCTAssertEqual(transferFake.publishedMetadata.last?.session.drivingKPI, computedKPI)
        XCTAssertEqual(localFake.clearPendingCalls.count, 2)
        XCTAssertEqual(localFake.clearPendingCalls.last?.expectedDrivingKPIComputedAt, computedKPI.computedAt)
        XCTAssertFalse(localFake.pendingPublishIDs.contains(local.id))
    }

    private func makeUseCase(
        local: StopReviewSyncLocalFake,
        transfer: StopReviewSyncTransferFake
    ) -> SynchronizeConnectionSessionsUseCase {
        SynchronizeConnectionSessionsUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            sessionErasureRepository: local,
            transferRepository: transfer,
            role: .iPhone
        )
    }

    private func makeEndedSession(
        id: ConnectionSessionID = ConnectionSessionID(),
        cloudState: ConnectionSessionCloudSyncState,
        manifestDigest: String?,
        drivingKPI: ConnectionSessionDrivingKPI?
    ) -> ConnectionSession {
        var session = ConnectionSession(
            id: id,
            accountIdentifier: Self.account,
            startedAt: Date(timeIntervalSince1970: 100),
            drivingKPI: drivingKPI
        )
        session.endedAt = Date(timeIntervalSince1970: 200)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 5,
            byteCount: 20,
            localState: .available,
            cloudState: cloudState,
            manifestDigest: manifestDigest,
            macImportReceipt: nil,
            lastAccessedAt: nil
        )
        return session
    }
}
