import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 実体の `ConnectionSessionRawLogRepository` へ委譲しつつ `entries(for:after:limit:)` のみ障害注入できるテストラッパーです。
final class FaultInjectingRawLogRepository: ConnectionSessionRawLogRepository {
    private let base: any ConnectionSessionRawLogRepository
    var onEntriesFetch: ((ConnectionSessionID, Int64?) throws -> Void)?

    /// 実体リポジトリを保持して生成します。
    ///
    /// 責務: 障害注入以外の全操作を実体リポジトリへ委譲します。
    /// - Parameter base: 委譲先の Raw ログ保存先。
    init(base: any ConnectionSessionRawLogRepository) {
        self.base = base
    }

    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
        try base.entries(for: sessionID)
    }

    func entryCount(for sessionID: ConnectionSessionID) throws -> Int {
        try base.entryCount(for: sessionID)
    }

    func entries(for sessionID: ConnectionSessionID, after sequence: Int64?, limit: Int) throws -> [ConnectionSessionRawLogEntry] {
        try onEntriesFetch?(sessionID, sequence)
        return try base.entries(for: sessionID, after: sequence, limit: limit)
    }

    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] {
        try base.entries(for: vehicleID, accountIdentifier: accountIdentifier)
    }

    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {
        try base.markCloudUploaded(sessionID: sessionID, manifestDigest: manifestDigest)
    }

    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {
        try base.markCloudUploadFailed(sessionID: sessionID)
    }

    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {
        try base.markMacImported(receipt, sessionID: sessionID)
    }

    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        try base.importVerifiedTransfer(transfer)
    }

    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {
        try base.restoreVerifiedTransfer(transfer)
    }

    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws {
        try base.markRawLogAccessed(at: date, sessionID: sessionID)
    }

    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {
        try base.removeLocalEntries(for: sessionID)
    }
}
