import Foundation
@testable import ProjectZD8
import ZD8Domain

/// アップロード・削除・同期をセッション単位で一時停止・失敗させられる転送境界 Fake です。
@MainActor
final class ConnectionHistoryQueueTransferFake: ConnectionSessionTransferRepository {
    /// アップロード開始順に記録されたセッション識別子です。
    private(set) var uploadedSessionIDs: [ConnectionSessionID] = []
    /// `deletedSessionIDs(for:)` が呼び出された累計回数です。
    private(set) var fetchDeletedCallCount = 0
    /// セッション ID ごとに `deleteSession` で投げるエラーです。
    var deleteErrorsBySessionID: [ConnectionSessionID: any Error] = [:]
    /// 一時停止対象にするアップロード対象セッション一覧です。
    var pauseOnUploadSessionIDs: Set<ConnectionSessionID> = []
    /// 一時停止対象にする削除対象セッション一覧です。
    var pauseOnDeleteSessionIDs: Set<ConnectionSessionID> = []
    /// `deletedSessionIDs` 照会で一時停止するかどうかです。
    var pauseOnFetchDeletedSessionIDs = false
    /// アップロードの一時停止ゲートです。
    private let uploadPauseBox = ConnectionHistoryQueuePauseBox<ConnectionSessionID, String>()
    /// 削除の一時停止ゲートです。
    private let deletePauseBox = ConnectionHistoryQueuePauseBox<ConnectionSessionID, Void>()
    /// 削除マーカー照会の一時停止ゲートです。
    private let fetchDeletedPauseBox = ConnectionHistoryQueuePauseBox<Int, Set<ConnectionSessionID>>()

    /// 削除マーカー照会が停止中かどうかです。
    var isFetchDeletedPaused: Bool { fetchDeletedPauseBox.isWaiting(for: 0) }

    /// 進捗通知なしのアップロードを実行します。
    ///
    /// 責務: 進捗付き実装へ委譲してアップロードを処理します。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        try await upload(package, for: accountIdentifier) { _ in }
    }

    /// 指定セッションのアップロードを記録し、対象なら停止ゲートで待機します。
    ///
    /// 責務: 開始順序の観測と任意セッションでの一時停止・エラー注入を行います。
    func upload(
        _ package: ConnectionSessionTransferPackage,
        for accountIdentifier: String,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> String {
        let sessionID = package.sessionID
        uploadedSessionIDs.append(sessionID)
        progress(0.5)
        if pauseOnUploadSessionIDs.contains(sessionID) {
            return try await uploadPauseBox.pause(for: sessionID)
        }
        return "digest-\(sessionID.rawValue.uuidString)"
    }

    /// テスト対象外の転送一覧取得として空配列を返します。
    ///
    /// 責務: 空の検証済み転送一覧を返します。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    /// テスト対象外の Mac 受領証公開を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// テスト対象外の Mac 受領証取得として空配列を返します。
    ///
    /// 責務: 空の受領証一覧を返します。
    func downloadMacReceipts(
        for accountIdentifier: String
    ) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }

    /// 削除マーカー照会を実行し、呼び出し回数を記録した上で設定時は停止ゲートで待機します。
    ///
    /// 責務: 同期タスクの停止点と同期呼出回数の観測を提供します。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        fetchDeletedCallCount += 1
        guard pauseOnFetchDeletedSessionIDs else { return [] }
        return try await fetchDeletedPauseBox.pause(for: 0)
    }

    /// 全端末セッション削除を実行し、設定エラーの送出または停止ゲートでの待機を行います。
    ///
    /// 責務: 削除処理の失敗注入・一時停止・キャンセル観測を可能にします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {
        if let error = deleteErrorsBySessionID[sessionID] {
            throw error
        }
        if pauseOnDeleteSessionIDs.contains(sessionID) {
            try await deletePauseBox.pause(for: sessionID)
        }
    }

    /// テスト対象外のアカウント全削除を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func deleteAll(for accountIdentifier: String) async throws {}

    /// 指定セッションのアップロードが一時停止に到達するまで待ちます。
    ///
    /// 責務: テスト手順の同期点を決定的に揃えます。
    func waitUntilUploadPaused(for sessionID: ConnectionSessionID) async {
        await LocationRecordingBoundedWaiter.waitUntil("アップロード一時停止") { uploadPauseBox.isWaiting(for: sessionID) }
    }

    /// 一時停止中のアップロードを固定ダイジェストで再開します。
    ///
    /// 責務: 停止していたアップロードを成功させます。
    func resumePausedUpload(for sessionID: ConnectionSessionID) {
        uploadPauseBox.resume(for: sessionID, returning: "digest-\(sessionID.rawValue.uuidString)")
    }

    /// 一時停止中のアップロードを指定エラーで失敗させます。
    ///
    /// 責務: 停止していたアップロードへ失敗を注入します。
    func failPausedUpload(for sessionID: ConnectionSessionID, error: any Error) {
        uploadPauseBox.fail(for: sessionID, error: error)
    }

    /// 指定セッションの削除が一時停止に到達するまで待ちます。
    ///
    /// 責務: テスト手順の同期点を決定的に揃えます。
    func waitUntilDeletePaused(for sessionID: ConnectionSessionID) async {
        await LocationRecordingBoundedWaiter.waitUntil("削除一時停止") { deletePauseBox.isWaiting(for: sessionID) }
    }

    /// 一時停止中の削除を完了させます。
    ///
    /// 責務: 停止していた削除を成功させます。
    func resumePausedDelete(for sessionID: ConnectionSessionID) {
        deletePauseBox.resume(for: sessionID, returning: ())
    }

    /// 一時停止中の削除を指定エラーで失敗させます。
    ///
    /// 責務: 停止していた削除処理へ失敗を注入します。
    func failPausedDelete(for sessionID: ConnectionSessionID, error: any Error) {
        deletePauseBox.fail(for: sessionID, error: error)
    }

    /// 削除マーカー照会が一時停止に到達するまで待ちます。
    ///
    /// 責務: 同期タスクの停止点を決定的に揃えます。
    func waitUntilFetchDeletedPaused() async {
        await LocationRecordingBoundedWaiter.waitUntil("削除マーカー照会一時停止") { fetchDeletedPauseBox.isWaiting(for: 0) }
    }

    /// 一時停止中の削除マーカー照会を指定結果で再開します。
    ///
    /// 責務: 停止していた同期タスクを完了へ進めます。
    func resumePausedFetchDeleted(returning ids: Set<ConnectionSessionID> = []) {
        fetchDeletedPauseBox.resume(for: 0, returning: ids)
    }
}
