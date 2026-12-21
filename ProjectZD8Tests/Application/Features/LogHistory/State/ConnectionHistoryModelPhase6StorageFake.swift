import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `ConnectionHistoryModelPhase6Tests` 向けのローカル保存先 Fake です。
final class ConnectionHistoryModelPhase6StorageFake:
    ConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository {
    /// 保持しているセッション一覧です。
    var storedSessions: [ConnectionSession]
    /// `removeLocalEntries` で投げるエラーです。
    var removeLocalError: (any Error)?
    /// `removeLocalEntries` が呼ばれたセッションIDです。
    private(set) var removedLocalSessionIDs: [ConnectionSessionID] = []
    /// `sessions(for:)` が呼ばれた回数です。
    private(set) var loadCallCount = 0

    /// 初期セッション一覧を指定して生成します。
    ///
    /// 責務: メモリ上のセッション一覧と Raw 削除失敗注入状態を初期化します。
    init(sessions: [ConnectionSession]) {
        self.storedSessions = sessions
    }

    /// セッションを保存します。
    ///
    /// 責務: ID が一致するセッションを新しい内容で置き換えます。
    func save(_ session: ConnectionSession) throws {
        storedSessions.removeAll { $0.id == session.id }
        storedSessions.append(session)
    }

    /// 指定アカウントのセッション一覧を返します。
    ///
    /// 責務: 呼び出し回数を記録しつつ該当アカウントのセッションを返します。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        loadCallCount += 1
        return storedSessions
            .filter { $0.accountIdentifier == accountIdentifier }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// テスト用の最小 Raw ログを返します。
    ///
    /// 責務: Raw アップロード実行時に空でないペイロードを供給します。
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

    /// CloudKit 保存済み状態を反映します。
    ///
    /// 責務: アップロード成功後の状態をローカルへ反映します。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.cloudState = .uploaded
        storedSessions[index].rawLogSummary.manifestDigest = manifestDigest
    }

    /// CloudKit 失敗状態を反映します。
    ///
    /// 責務: アップロード失敗後の状態をローカルへ反映します。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.cloudState = .failed
    }

    /// テスト対象外の Mac 受領証反映を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}

    /// テスト対象外の検証済み転送取込を受理します。
    ///
    /// 責務: プロトコル要件を満たします。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}

    /// ローカル Raw 除去を実行し、設定時はエラーを投げます。
    ///
    /// 責務: 自動退避および手動 Raw 除去の成功・失敗・キャンセルを再現します。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {
        if let removeLocalError {
            throw removeLocalError
        }
        removedLocalSessionIDs.append(sessionID)
        guard let index = storedSessions.firstIndex(where: { $0.id == sessionID }) else { return }
        storedSessions[index].rawLogSummary.localState = .removed
    }

    /// セッションをローカル保存先から削除します。
    ///
    /// 責務: 他端末削除マーカー検出時などの物理削除を再現します。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {
        storedSessions.removeAll { $0.id == sessionID && $0.accountIdentifier == accountIdentifier }
    }
}
