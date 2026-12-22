import Foundation
import GRDB
@testable import ProjectZD8
import ZD8Domain

/// 一括ダウンロードテスト用の擬似エラーです。
enum BatchFakeError: Error {
    /// 一時的な通信エラーです。
    case network
}

/// 複数セッションの一括転送・部分失敗・進捗・待機制御を再現するテスト用リポジトリです。
@MainActor
final class BatchRawTransferFake: ConnectionSessionTransferRepository {
    /// セッションごとの検証済み転送マップです。
    private let transfers: [ConnectionSessionID: VerifiedConnectionSessionTransfer]
    /// 失敗させるセッションのエラーマップです。
    private let failingSessionIDs: [ConnectionSessionID: any Error]
    /// 進捗通知ステップです。
    private let progressSteps: [Double]
    /// ダウンロード時に呼び出すフックです。
    private let onDownload: (@MainActor (ConnectionSessionID) async throws -> Void)?
    /// `downloadTransfer` が呼び出されたセッション ID の履歴です。
    private(set) var downloadedSessionIDs: [ConnectionSessionID] = []

    /// 転送マップ・失敗マップ・進捗ステップを指定して生成します。
    ///
    /// 責務: セッション ID ごとの応答・失敗・待機制御をテストから差し込めるようにします。
    init(
        transfers: [ConnectionSessionID: VerifiedConnectionSessionTransfer] = [:],
        failingSessionIDs: [ConnectionSessionID: any Error] = [:],
        progressSteps: [Double] = [0.0, 1.0],
        onDownload: (@MainActor (ConnectionSessionID) async throws -> Void)? = nil
    ) {
        self.transfers = transfers
        self.failingSessionIDs = failingSessionIDs
        self.progressSteps = progressSteps
        self.onDownload = onDownload
    }

    /// このテストではアップロードを実行しません。
    ///
    /// 責務: 未使用の契約を失敗で満たします。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        throw ConnectionSessionRepositoryError.invalidState
    }

    /// 保持している全転送を返します。
    ///
    /// 責務: 全件取得契約を満たします。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] {
        Array(transfers.values)
    }

    /// 単一セッション転送を進捗付きで返します。
    ///
    /// 責務: 失敗指定・進捗通知・外部待機フックを順に適用して検証済み転送を返します。
    func downloadTransfer(
        sessionID: ConnectionSessionID,
        for accountIdentifier: String,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> VerifiedConnectionSessionTransfer {
        downloadedSessionIDs.append(sessionID)
        try await onDownload?(sessionID)
        try Task.checkCancellation()
        if let error = failingSessionIDs[sessionID] {
            throw error
        }
        for step in progressSteps {
            progress(step)
        }
        guard let transfer = transfers[sessionID] else {
            throw ConnectionSessionRepositoryError.invalidState
        }
        return transfer
    }

    /// 進捗なし版単一転送取得を委譲します。
    ///
    /// 責務: プロトコル準拠のフォールバック実装を提供します。
    func downloadTransfer(sessionID: ConnectionSessionID, for accountIdentifier: String) async throws -> VerifiedConnectionSessionTransfer {
        try await downloadTransfer(sessionID: sessionID, for: accountIdentifier, progress: { _ in })
    }

    /// このテストでは受領証公開を行いません。
    ///
    /// 責務: 未使用の契約を空実装で満たします。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// このテストでは空の受領証一覧を返します。
    ///
    /// 責務: 未使用の契約を空配列で満たします。
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] {
        []
    }

    /// このテストでは削除墓石を空で返します。
    ///
    /// 責務: 未使用の契約を空集合で満たします。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        []
    }

    /// このテストでは単一削除を行いません。
    ///
    /// 責務: 未使用の契約を空実装で満たします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}

    /// このテストでは全削除を行いません。
    ///
    /// 責務: 未使用の契約を空実装で満たします。
    func deleteAll(for accountIdentifier: String) async throws {}
}

/// 一括ダウンロードテスト用のインメモリ GRDB セッション・転送データ生成ヘルパーです。
@MainActor
enum BatchDownloadTestFixture {
    /// 退避済み（`.removed`）セッションをインメモリ GRDB へ登録します。
    ///
    /// 責務: 指定車両・アカウント・開始時刻の `.removed` 接続セッションを作成して永続化します。
    static func insertRemovedSession(
        in repository: GRDBConnectionSessionRepository,
        vehicleID: VehicleID?,
        accountIdentifier: String = "account",
        startedAt seconds: TimeInterval,
        byteCount: Int64
    ) throws -> ConnectionSession {
        let vehicle = vehicleID.map { ConnectionSessionVehicle(id: $0, name: "ZD8", displayIdentifier: "ZD8-001") }
        var session = ConnectionSession(
            accountIdentifier: accountIdentifier,
            startedAt: Date(timeIntervalSince1970: seconds),
            vehicle: vehicle
        )
        session.endedAt = Date(timeIntervalSince1970: seconds + 10)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: byteCount,
            localState: .removed,
            cloudState: .uploaded,
            manifestDigest: "manifest",
            macImportReceipt: nil
        )
        try repository.importCloudMetadata(ConnectionSessionCloudMetadata(session: session, manifestDigest: "manifest"))
        return session
    }

    /// Raw ログが空（`.empty`）のセッションをインメモリ GRDB へ登録します。
    ///
    /// 責務: ダウンロード対象外となる `.empty` セッションを作成して永続化します。
    static func insertEmptySession(
        in repository: GRDBConnectionSessionRepository,
        vehicleID: VehicleID,
        accountIdentifier: String = "account",
        startedAt seconds: TimeInterval
    ) throws -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: accountIdentifier,
            startedAt: Date(timeIntervalSince1970: seconds),
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "ZD8", displayIdentifier: "ZD8-001")
        )
        session.endedAt = Date(timeIntervalSince1970: seconds + 10)
        session.endReason = .userDisconnected
        session.rawLogSummary = .empty
        try repository.save(session)
        return session
    }

    /// ローカル Raw 保有（`.available`）セッションをインメモリ GRDB へ登録します。
    ///
    /// 責務: `.available` 状態の接続セッションを作成して永続化します。
    static func insertAvailableSession(
        in repository: GRDBConnectionSessionRepository,
        vehicleID: VehicleID,
        startedAt seconds: TimeInterval,
        byteCount: Int64 = 100,
        cloudState: ConnectionSessionCloudSyncState = .uploaded,
        lastAccessedAt: Date? = nil
    ) throws -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "account",
            startedAt: Date(timeIntervalSince1970: seconds),
            vehicle: ConnectionSessionVehicle(id: vehicleID, name: "ZD8", displayIdentifier: "ZD8-001")
        )
        session.endedAt = Date(timeIntervalSince1970: seconds + 10)
        session.endReason = .userDisconnected
        try repository.save(session)
        let entry = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: Date(timeIntervalSince1970: seconds + 5),
            batchElapsedNanoseconds: 1,
            service: 0x01,
            pid: 0x0C,
            payload: Array(repeating: 0x01, count: max(1, Int(byteCount)))
        )
        let transfer = VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: [entry]),
            manifestDigest: "manifest"
        )
        try repository.importVerifiedTransfer(transfer)
        if cloudState == .uploaded {
            try repository.markCloudUploaded(sessionID: session.id, manifestDigest: "manifest")
        }
        if let lastAccessedAt {
            try repository.markRawLogAccessed(at: lastAccessedAt, sessionID: session.id)
        }
        return session
    }

    /// 検証済み転送データを生成します。
    ///
    /// 責務: 指定セッションに対応するテスト用 Raw エントリ付き転送 Payload を返します。
    static func makeTransfer(for session: ConnectionSession) -> VerifiedConnectionSessionTransfer {
        let entry = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: session.startedAt.addingTimeInterval(5),
            batchElapsedNanoseconds: 1,
            service: 0x01,
            pid: 0x0C,
            payload: [0x1A, 0xF8]
        )
        return VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: [entry]),
            manifestDigest: "manifest"
        )
    }

    /// 条件が成立するまで実行機会を譲ります。
    ///
    /// 責務: 実時間待ちなしで非同期状態の到達を待機します。
    @MainActor
    static func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }
}
