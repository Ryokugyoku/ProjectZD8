import Foundation
@testable import ProjectZD8
import ZD8Domain

/// `ComputeConnectionSessionAcquisitionLoadSummaryUseCaseTests` で使用するセッション・Rawログ保存先フェイクです。
@MainActor
final class LoadSummaryComputationStorageFake: ConnectionSessionRepository, ConnectionSessionRawLogRepository {
    /// メモリ内セッション保存領域です。
    var storage: [ConnectionSessionID: ConnectionSession] = [:]
    /// セッションIDごとのRawログ配列です。
    var rawEntries: [ConnectionSessionID: [ConnectionSessionRawLogEntry]] = [:]
    /// ページング読取で渡されたカーソル履歴です。
    var pagedCursors: [Int64?] = []
    /// `saveAcquisitionLoadSummary` が呼ばれた回数です。
    var saveAttemptCount = 0
    /// `saveAcquisitionLoadSummary` で実際に保存された要約履歴です。
    var savedSummaries: [(ConnectionSessionID, ConnectionSessionAcquisitionLoadSummary)] = []
    /// Rawログ読取時に送出する任意エラーです。
    var rawReadError: (any Error)?
    /// ページング読取時に発火するフックです（動的競合の再現用）。
    var onPagedRead: ((ConnectionSessionID, Int64?) throws -> Void)?
    /// 負荷要約保存時に送出する任意エラーです。
    var saveError: (any Error)?

    /// セッションを保存します。
    ///
    /// 責務: メモリ内ストレージへセッションを登録・更新します。
    func save(_ session: ConnectionSession) throws {
        storage[session.id] = session
    }

    /// 指定アカウントに属するセッション一覧を返します。
    ///
    /// 責務: 所有アカウント一致セッションを返します。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        storage.values.filter { $0.accountIdentifier == accountIdentifier }
    }

    /// 終了済み未集計セッションへ負荷要約を原子的に保存します。
    ///
    /// 責務: 所有者一致・終了済み・未集計の場合のみ保存し、既存保存済み時は `nil` を返して先勝ち競合を再現します。
    func saveAcquisitionLoadSummary(
        _ summary: ConnectionSessionAcquisitionLoadSummary,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        saveAttemptCount += 1
        if let saveError { throw saveError }
        guard var target = storage[sessionID],
              target.accountIdentifier == accountIdentifier,
              target.endedAt != nil,
              target.acquisitionLoadSummary == nil else {
            return nil
        }
        target.acquisitionLoadSummary = summary
        storage[sessionID] = target
        savedSummaries.append((sessionID, summary))
        return target
    }

    /// セッション全件のRawログを返します。
    ///
    /// 責務: `rawReadError` 指定時は送出し、通常時は登録済みRaw配列を返します。
    func entries(for sessionID: ConnectionSessionID) throws -> [ConnectionSessionRawLogEntry] {
        if let rawReadError { throw rawReadError }
        return rawEntries[sessionID] ?? []
    }

    /// 指定カーソル以降のRawログを上限件数まで返します。
    ///
    /// 責務: ページング境界検証のため呼出カーソルを記録し、`sequence` 昇順で1ページ返します。
    func entries(
        for sessionID: ConnectionSessionID,
        after sequence: Int64?,
        limit: Int
    ) throws -> [ConnectionSessionRawLogEntry] {
        if let rawReadError { throw rawReadError }
        pagedCursors.append(sequence)
        try onPagedRead?(sessionID, sequence)
        let lowerBound = sequence ?? -1
        return Array(
            (rawEntries[sessionID] ?? [])
                .filter { $0.sequence > lowerBound }
                .sorted { $0.sequence < $1.sequence }
                .prefix(limit)
        )
    }

    func entries(for vehicleID: VehicleID, accountIdentifier: String) throws -> [VehicleConnectionSessionRawLogEntry] { [] }
    func markCloudUploaded(sessionID: ConnectionSessionID, manifestDigest: String) throws {}
    func markCloudUploadFailed(sessionID: ConnectionSessionID) throws {}
    func markMacImported(_ receipt: ConnectionSessionMacImportReceipt, sessionID: ConnectionSessionID) throws {}
    func importVerifiedTransfer(_ transfer: VerifiedConnectionSessionTransfer) throws {}
    func removeLocalEntries(for sessionID: ConnectionSessionID) throws {}
}

/// `ComputeConnectionSessionAcquisitionLoadSummaryUseCaseTests` で使用する車両リポジトリフェイクです。
@MainActor
final class LoadSummaryVehicleRepositoryFake: VehicleRepository {
    private let vehicles: [VehicleProfile]
    private let error: (any Error)?

    /// 返却車両一覧または送出エラーを指定して初期化します。
    ///
    /// 責務: 車両型式解決の正常・障害シナリオを再現する固定応答境界を構築します。
    init(vehicles: [VehicleProfile] = [], error: (any Error)? = nil) {
        self.vehicles = vehicles
        self.error = error
    }

    /// 有効な車両一覧を返します。
    ///
    /// 責務: エラー指定時は送出し、通常時は登録済み車両一覧を返します。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let error { throw error }
        return vehicles
    }

    /// 削除墓石を含む車両一覧を返します。
    ///
    /// 責務: エラー指定時は送出し、通常時は登録済み車両一覧を返します。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        if let error { throw error }
        return vehicles
    }

    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {}
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {}
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {}
    func deleteAllVehicles(for accountIdentifier: String) async throws {}
}
