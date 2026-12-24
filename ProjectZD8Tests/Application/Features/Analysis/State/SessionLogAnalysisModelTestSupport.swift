import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 固定の PID 定義を返す Fake です。
struct StaticSessionLogDefinitionRepository: OBDPIDDefinitionRepository {
    let definitionsList: [OBDPIDDefinition]

    /// 保持している PID 定義一覧を返します。
    ///
    /// 責務: 登録済み定義の配列を返します。
    func definitions() throws -> [OBDPIDDefinition] { definitionsList }

    /// テスト対象外のため何もしません。
    ///
    /// 責務: プロトコル準拠のために保存を受け流します。
    func upsert(_ definition: OBDPIDDefinition) throws {}

    /// 一致する PID 定義を返します。
    ///
    /// 責務: Service と PID に一致する先頭要素を返します。
    func definition(service: UInt8, pid: UInt16, header: UInt16?) throws -> OBDPIDDefinition? {
        definitionsList.first { $0.service == service && $0.pid == pid && $0.header == header }
    }
}

/// Raw エントリ取得のフックや失敗注入を制御できる Raw ログ Fake です。
@MainActor
final class ScriptedSessionLogRawRepository: ConnectionSessionRawLogRepository {
    var entriesBySession: [ConnectionSessionID: [ConnectionSessionRawLogEntry]] = [:]
    var entryCountError: Error?
    var onEntriesFetch: ((ConnectionSessionID, Int64?) throws -> Void)?
    private(set) var entryCountCalls = 0

    /// 全エントリを返します。
    ///
    /// 責務: テスト対象セッションのエントリ配列を返します。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
        entriesBySession[sessionID] ?? []
    }

    /// 件数を返します。設定時はエラーを投げます。
    ///
    /// 責務: 読込エラーの注入境界を提供します。
    func entryCount(for sessionID: ConnectionSessionID) throws -> Int {
        entryCountCalls += 1
        if let entryCountError { throw entryCountError }
        return entriesBySession[sessionID]?.count ?? 0
    }

    /// カーソル付きでエントリを返します。フック設定時は読込直前に実行します。
    ///
    /// 責務: `DecodeSessionLogTimelineUseCase` の各バッチ読込時にフックを発火し、切替・失敗を制御します。
    func entries(for sessionID: ConnectionSessionID, after sequence: Int64?, limit: Int) throws -> [ConnectionSessionRawLogEntry] {
        try onEntriesFetch?(sessionID, sequence)
        let all = entriesBySession[sessionID] ?? []
        let filtered = sequence.map { seq in all.filter { $0.sequence > seq } } ?? all
        return Array(filtered.prefix(limit))
    }

    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func restoreVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func markRawLogAccessed(at date: Date, sessionID: ConnectionSessionID) throws {}
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}
}
