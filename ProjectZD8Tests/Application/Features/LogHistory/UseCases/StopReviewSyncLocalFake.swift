import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 停止確認同期および履歴モデル同期テスト向けのローカル保存境界 Fake です。
final class StopReviewSyncLocalFake:
    ConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository {
    /// 保持しているセッション一覧です。
    var storedSessions: [ConnectionSession]
    /// 再公開待ちセッション ID 集合です。
    var pendingPublishIDs: Set<ConnectionSessionID>
    /// 4 引数 CAS クリアの呼び出し履歴です。
    private(set) var clearPendingCalls: [
        (
            sessionID: ConnectionSessionID,
            expectedVehicleUpdatedAt: Date?,
            expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
            expectedDrivingKPIComputedAt: Date?
        )
    ] = []
    /// 取り込まれた CloudKit 概要一覧です。
    private(set) var importedMetadata: [ConnectionSessionCloudMetadata] = []
    /// 反映された Mac 受領証一覧です。
    private(set) var markedReceipts: [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] = []

    /// 初期セッション一覧と再公開待ち ID 集合で初期化します。
    ///
    /// 責務: テスト用のメモリ内セッション・再公開フラグ状態を準備します。
    init(sessions: [ConnectionSession], pendingPublishIDs: Set<ConnectionSessionID> = []) {
        self.storedSessions = sessions
        self.pendingPublishIDs = pendingPublishIDs
    }

    func save(_ session: ConnectionSession) throws {
        storedSessions.removeAll { $0.id == session.id }
        storedSessions.append(session)
    }

    func saveUserInitiatedStopReview(_ session: ConnectionSession) throws -> ConnectionSession {
        guard let index = storedSessions.firstIndex(where: { $0.id == session.id }),
              storedSessions[index].accountIdentifier == session.accountIdentifier,
              storedSessions[index].endedAt != nil,
              storedSessions[index].needsStopReview else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        storedSessions[index].stopReviewDecision = .userInitiated
        pendingPublishIDs.insert(session.id)
        return storedSessions[index]
    }

    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storedSessions.filter { $0.accountIdentifier == accountIdentifier }
    }

    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
        [
            ConnectionSessionRawLogEntry(
                sequence: 0,
                observedAt: Date(timeIntervalSince1970: 100),
                batchElapsedNanoseconds: 0,
                service: 0x01,
                pid: 0x0C,
                payload: [0x01]
            )
        ]
    }

    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] {
        []
    }

    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.cloudState = .uploaded
        storedSessions[index].rawLogSummary.manifestDigest = manifestDigest
    }

    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.cloudState = .failed
    }

    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {
        markedReceipts.append((sessionID, receipt))
    }

    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}

    func importCloudMetadata(_ metadata: ConnectionSessionCloudMetadata) throws {
        importedMetadata.append(metadata)
        if let index = storedSessions.firstIndex(where: { $0.id == metadata.session.id }) {
            storedSessions[index] = metadata.session
        } else {
            storedSessions.append(metadata.session)
        }
    }

    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}

    func pendingMetadataPublishSessionIDs(for accountIdentifier: String) throws -> Set<ConnectionSessionID> {
        pendingPublishIDs
    }

    func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
        expectedDrivingKPIComputedAt: Date?
    ) throws {
        clearPendingCalls.append((
            sessionID,
            expectedVehicleUpdatedAt,
            expectedStopReviewDecision,
            expectedDrivingKPIComputedAt
        ))
        guard let current = storedSessions.first(where: { $0.id == sessionID }),
              current.vehicleUpdatedAt == expectedVehicleUpdatedAt,
              current.stopReviewDecision == expectedStopReviewDecision,
              ConnectionSessionMetadataReconciliationPolicy.optionalDatesMatchTransferPrecision(
                  current.drivingKPI?.computedAt,
                  expectedDrivingKPIComputedAt
              ) else {
            return
        }
        pendingPublishIDs.remove(sessionID)
    }

    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {
        storedSessions.removeAll { $0.id == sessionID && $0.accountIdentifier == accountIdentifier }
    }
}
