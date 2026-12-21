import Foundation
@testable import ProjectZD8
import ZD8Domain

/// キャンセル可能な一時停止ゲートを汎用管理するテスト用ヘルパーです。
@MainActor
final class ConnectionHistoryQueuePauseBox<Key: Hashable & Sendable, Value: Sendable> {
    /// 待機中の継続マップです。
    private var continuations: [Key: CheckedContinuation<Value, any Error>] = [:]

    /// 指定キーが停止待機中かどうかを返します。
    ///
    /// 責務: テスト側からの待機到達判定を提供します。
    func isWaiting(for key: Key) -> Bool {
        continuations[key] != nil
    }

    /// 指定キーで再開またはキャンセルされるまで待機します。
    ///
    /// 責務: 非同期処理を任意の境界で一時停止させ、タスクキャンセル時には即時離脱します。
    func pause(for key: Key) async throws -> Value {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Value, any Error>) in
                enqueue(continuation, for: key)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancel(for: key)
            }
        }
    }

    /// 待機継続を登録します。既にキャンセル済みなら即時終了します。
    ///
    /// 責務: 登録とキャンセル検査を同期的に実行します。
    private func enqueue(_ continuation: CheckedContinuation<Value, any Error>, for key: Key) {
        if Task.isCancelled {
            continuation.resume(throwing: CancellationError())
            return
        }
        continuations[key] = continuation
    }

    /// 指定キーの待機継続をキャンセルで再開します。
    ///
    /// 責務: `@MainActor` 上で安全に 1 回だけ継続を再開します。
    private func cancel(for key: Key) {
        continuations.removeValue(forKey: key)?.resume(throwing: CancellationError())
    }

    /// 指定キーの待機を成功値で再開します。
    ///
    /// 責務: 一時停止中の処理を正常完了へ進めます。
    func resume(for key: Key, returning value: Value) {
        continuations.removeValue(forKey: key)?.resume(returning: value)
    }

    /// 指定キーの待機をエラーで再開します。
    ///
    /// 責務: 一時停止中の処理へ任意の失敗を注入します。
    func fail(for key: Key, error: any Error) {
        continuations.removeValue(forKey: key)?.resume(throwing: error)
    }
}

/// アップロード・削除・同期をセッション単位で一時停止・失敗させられる転送境界 Fake です。
@MainActor
final class ConnectionHistoryQueueTransferFake: ConnectionSessionTransferRepository {
    /// アップロード開始順に記録されたセッション識別子です。
    private(set) var uploadedSessionIDs: [ConnectionSessionID] = []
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

    /// 削除マーカー照会を実行し、設定時は停止ゲートで待機します。
    ///
    /// 責務: 同期タスクの停止点を提供します。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        guard pauseOnFetchDeletedSessionIDs else { return [] }
        return try await fetchDeletedPauseBox.pause(for: 0)
    }

    /// 全端末セッション削除を実行し、対象なら停止ゲートで待機します。
    ///
    /// 責務: 削除処理の一時停止とキャンセル観測を可能にします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {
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
}
