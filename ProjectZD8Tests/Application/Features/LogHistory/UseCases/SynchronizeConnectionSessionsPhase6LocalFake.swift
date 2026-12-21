import Foundation
@testable import ProjectZD8
import ZD8Domain

/// Phase 6 同期テスト向けのローカル保存境界 Fake です。
final class SynchronizeConnectionSessionsPhase6LocalFake:
    ConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository {
    /// 保持しているセッション一覧です。
    var storedSessions: [ConnectionSession]
    /// 再公開待ちセッションID集合です。
    var pendingPublishIDs: Set<ConnectionSessionID>
    /// `clearMetadataPendingPublish` 呼び出し記録です。
    private(set) var clearPendingCalls: [(sessionID: ConnectionSessionID, expectedVehicleUpdatedAt: Date?)] = []
    /// `importCloudMetadata` で取り込まれた概要一覧です。
    private(set) var importedMetadata: [ConnectionSessionCloudMetadata] = []
    /// `markMacImported` で反映された受領証記録です。
    private(set) var markedReceipts: [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] = []
    /// `deleteSession` で物理削除されたセッションIDです。
    private(set) var deletedSessionIDs: [ConnectionSessionID] = []

    /// 初期セッション一覧と再公開待ちID集合を指定して生成します。
    ///
    /// 責務: 同期前後でローカルセッション状態・CAS再公開フラグ・削除履歴を観測可能な保存先を作ります。
    init(
        sessions: [ConnectionSession],
        pendingPublishIDs: Set<ConnectionSessionID> = []
    ) {
        self.storedSessions = sessions
        self.pendingPublishIDs = pendingPublishIDs
    }

    /// セッションを保存または置き換えます。
    ///
    /// 責務: ID一致の既存セッションを新しい内容で置き換えます。
    func save(_ session: ConnectionSession) throws {
        storedSessions.removeAll { $0.id == session.id }
        storedSessions.append(session)
    }

    /// 指定アカウントのセッション一覧を返します。
    ///
    /// 責務: 所有アカウントが一致するセッションを返します。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storedSessions.filter { $0.accountIdentifier == accountIdentifier }
    }

    /// テスト用の最小 Raw ログ1件を返します。
    ///
    /// 責務: アップロード実行時に空でない有効な転送パッケージを構築します。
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

    /// テスト対象外の車両別 Raw ログ照会へ空配列を返します。
    ///
    /// 責務: プロトコル要件を満たします。
    func entries(
        for vehicleID: VehicleID,
        accountIdentifier: String
    ) throws -> [VehicleConnectionSessionRawLogEntry] {
        []
    }

    /// CloudKit 保存済み状態と Manifest をローカルへ反映します。
    ///
    /// 責務: アップロード完了をテスト状態へ記録します。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.cloudState = .uploaded
        storedSessions[index].rawLogSummary.manifestDigest = manifestDigest
    }

    /// CloudKit 失敗状態をローカルへ反映します。
    ///
    /// 責務: アップロード失敗をテスト状態へ記録します。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.cloudState = .failed
    }

    /// Mac 受領証の反映を記録します。
    ///
    /// 責務: `applyMacReceipts` が除外されずに呼んだ受領証を検査可能にします。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {
        markedReceipts.append((sessionID, receipt))
    }

    /// テスト対象外の検証済み転送取込を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}

    /// 取り込まれた CloudKit 概要を記録します。
    ///
    /// 責務: 削除済みセッションが取込対象へ混入しないことを検証可能にします。
    func importCloudMetadata(_ metadata: ConnectionSessionCloudMetadata) throws {
        importedMetadata.append(metadata)
        if let index = storedSessions.firstIndex(where: { $0.id == metadata.session.id }) {
            storedSessions[index] = metadata.session
        } else {
            storedSessions.append(metadata.session)
        }
    }

    /// テスト対象外のローカル Raw 除去を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}

    /// 再公開待ちセッションID集合を返します。
    ///
    /// 責務: 後付け車両更新などで再公開待ちとなっているセッションIDを供給します。
    func pendingMetadataPublishSessionIDs(for accountIdentifier: String) throws -> Set<ConnectionSessionID> {
        pendingPublishIDs
    }

    /// 期待更新日時・停止確認結果・走行KPI算出日時が一致するときだけ再公開待ちフラグを CAS 解除します。
    ///
    /// 責務: 呼び出しを記録し、現在の `vehicleUpdatedAt`・`stopReviewDecision`・`drivingKPI?.computedAt` が一致する場合のみ `pendingPublishIDs` から外します。
    func clearMetadataPendingPublish(
        sessionID: ConnectionSessionID,
        expectedVehicleUpdatedAt: Date?,
        expectedStopReviewDecision: ConnectionSessionStopReviewDecision?,
        expectedDrivingKPIComputedAt: Date?
    ) throws {
        clearPendingCalls.append((sessionID, expectedVehicleUpdatedAt))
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

    /// セッションのローカル物理削除を記録して除去します。
    ///
    /// 責務: 削除マーカー検出時の物理削除を検証可能にします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {
        deletedSessionIDs.append(sessionID)
        storedSessions.removeAll { $0.id == sessionID && $0.accountIdentifier == accountIdentifier }
    }
}
