import Foundation
@testable import ProjectZD8
import ZD8Domain

/// Raw ダウンロードの保留・進捗送信・成否を制御できる転送 Fake です。
@MainActor
final class ScriptedSessionLogTransferRepository: ConnectionSessionTransferRepository {
    var holdsDownload = false
    private(set) var downloadCallCount = 0
    private var downloadContinuation: CheckedContinuation<VerifiedConnectionSessionTransfer, Error>?
    private var progressHandler: (@MainActor (Double) -> Void)?

    var isWaitingDownload: Bool { downloadContinuation != nil }

    /// 進捗コールバックを発火します。
    ///
    /// 責務: ダウンロード途中の進捗通知をテストから任意タイミングで送信します。
    func emitProgress(_ value: Double) {
        progressHandler?(value)
    }

    /// 保留中のダウンロードを結果またはエラーで再開します。
    ///
    /// 責務: 保留中の `downloadTransfer` を制御された結果で完了させます。
    func resumeDownload(with result: Result<VerifiedConnectionSessionTransfer, Error>) {
        holdsDownload = false
        let continuation = downloadContinuation
        downloadContinuation = nil
        continuation?.resume(with: result)
    }

    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        throw ConnectionSessionRepositoryError.invalidState
    }

    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    /// 進捗ハンドラを伴うオンデマンドダウンロードを実行・保留します。
    ///
    /// 責務: 進捗送信と保留制御により世代ズレテストを可能にします。
    func downloadTransfer(
        sessionID: ConnectionSessionID,
        for accountIdentifier: String,
        progress: @escaping @MainActor (Double) -> Void
    ) async throws -> VerifiedConnectionSessionTransfer {
        downloadCallCount += 1
        progressHandler = progress
        if holdsDownload {
            return try await withCheckedThrowingContinuation { continuation in
                downloadContinuation = continuation
            }
        }
        throw ConnectionSessionRepositoryError.invalidState
    }

    func downloadTransfer(
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws -> VerifiedConnectionSessionTransfer {
        try await downloadTransfer(sessionID: sessionID, for: accountIdentifier, progress: { _ in })
    }

    func publishMacReceipt(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> { [] }
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}
    func deleteAll(for accountIdentifier: String) async throws {}
}
