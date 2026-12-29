import Foundation
@testable import ProjectZD8
import ZD8Domain

/// セッション保存・Raw 状態更新・ローカル削除をメモリ上で整合させるテスト保存先です。
final class ConnectionHistoryQueueTestStorageFake:
    ConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository {
    /// 保持しているセッション一覧です。
    private var sessions: [ConnectionSession]
    /// `sessions(for:)` が呼び出された累計回数です。
    private(set) var sessionsQueryCount = 0

    /// 初期セッション一覧を指定して生成します。
    ///
    /// 責務: メモリ上のセッション一覧を初期化します。
    init(sessions: [ConnectionSession]) {
        self.sessions = sessions
    }

    /// セッションを保存します。
    ///
    /// 責務: 同一 ID のセッションを置き換えて保存します。
    func save(_ session: ConnectionSession) throws {
        sessions.removeAll { $0.id == session.id }
        sessions.append(session)
    }

    /// 指定アカウントのセッションを開始日時の新しい順で返します。
    ///
    /// 責務: アカウント別に履歴一覧を絞り込み、照会回数を記録します。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        sessionsQueryCount += 1
        return sessions
            .filter { $0.accountIdentifier == accountIdentifier }
            .sorted { $0.startedAt > $1.startedAt }
    }

    /// テスト対象外のセッション Raw ログ一覧として空配列を返します。
    ///
    /// 責務: アップロードパッケージ組み立て用の空配列を返します。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] { [] }

    /// テスト対象外の車両別 Raw ログ一覧として空配列を返します。
    ///
    /// 責務: 空の車両別 Raw ログ一覧を返します。
    func entries(for _: VehicleID, accountIdentifier _: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }

    /// 指定セッションの CloudKit 状態をアップロード済みに更新します。
    ///
    /// 責務: 同期後の再読込で送信済みとして扱われるようにします。
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].rawLogSummary.cloudState = .uploaded
        sessions[index].rawLogSummary.manifestDigest = manifestDigest
    }

    /// 指定セッションの CloudKit 状態を失敗に更新します。
    ///
    /// 責務: アップロード失敗後の状態をテスト保存先へ反映します。
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].rawLogSummary.cloudState = .failed
    }

    /// テスト対象外の Mac 受領証反映を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}

    /// テスト対象外の検証済み転送取込を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}

    /// 指定セッションのローカル Raw 状態を除去済みに更新します。
    ///
    /// 責務: 端末容量解放後の状態を再現します。
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].rawLogSummary.localState = .removed
    }

    /// 指定セッションをメモリ上の保存先から削除します。
    ///
    /// 責務: ローカル物理削除をテスト保存先へ反映します。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {
        sessions.removeAll { $0.id == sessionID && $0.accountIdentifier == accountIdentifier }
    }
}

/// アップロードキュー・排他コーディネータ検証用のモデルとストレージ一式です。
@MainActor
final class ConnectionHistoryUploadQueueTestHarness {
    /// 共有の排他コーディネータです。
    let coordinator = LogHistoryCloudSynchronizationCoordinator()
    /// セッション・Raw 状態のテスト保存先です。
    let storage: ConnectionHistoryQueueTestStorageFake
    /// 一時停止・失敗注入可能な転送境界です。
    let transfer = ConnectionHistoryQueueTransferFake()
    /// 検証対象の履歴モデルです。
    let model: ConnectionHistoryModel

    /// 初期セッション群でテスト一式を組み立てます。
    ///
    /// 責務: 同期・削除ユースケースと共有コーディネータを接続した `ConnectionHistoryModel` を構築します。
    init(sessions: [ConnectionSession]) {
        let storage = ConnectionHistoryQueueTestStorageFake(sessions: sessions)
        self.storage = storage
        let sync = SynchronizeConnectionSessionsUseCase(
            sessionRepository: storage,
            rawLogRepository: storage,
            sessionErasureRepository: storage,
            transferRepository: transfer,
            role: .iPhone
        )
        let deleteEverywhere = DeleteConnectionSessionEverywhereUseCase(
            localRepository: storage,
            transferRepository: transfer
        )
        model = ConnectionHistoryModel(
            repository: storage,
            synchronizeSessions: sync,
            deleteSessionEverywhere: deleteEverywhere,
            synchronizationCoordinator: coordinator
        )
    }

    /// 指定アカウントを有効化し、初回同期が完了するまで待機します。
    ///
    /// 責務: テスト前提となるアカウント読込と初回同期完了を揃えます。
    func activateAccount(_ identifier: String) async {
        model.send(.accountIdentifierChanged(identifier))
        await LocationRecordingBoundedWaiter.waitUntil("アカウント \(identifier) の同期完了") {
            model.state.syncPhase == .synchronized
        }
    }
}
