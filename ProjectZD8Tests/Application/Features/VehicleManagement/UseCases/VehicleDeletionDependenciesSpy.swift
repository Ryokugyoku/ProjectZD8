import Foundation
@testable import ProjectZD8
import ZD8Domain

/// 車両一括削除テストで観測する副作用です。
enum VehicleDeletionEvent: Equatable {
    /// CloudKit へ公開したセッション削除です。
    case cloud(ConnectionSessionID)
    /// 現在端末で物理削除したセッションです。
    case local(ConnectionSessionID)
    /// 最後に削除した車両プロフィールです。
    case vehicle(VehicleID)
}

/// 車両一括削除に必要な全永続化境界を記録可能に置き換えます。
@MainActor
final class VehicleDeletionDependenciesSpy:
    ConnectionSessionRepository,
    ConnectionSessionErasureRepository,
    ConnectionSessionTransferRepository,
    VehicleRepository {
    /// 履歴取得時に返す接続セッションです。
    private let storedSessions: [ConnectionSession]
    /// 発生順に記録した削除副作用です。
    private(set) var events: [VehicleDeletionEvent] = []
    /// 履歴読込の呼出回数です。
    private(set) var readCount = 0

    /// 取得対象セッションを固定して Spy を生成します。
    ///
    /// 責務: セッション取得結果を車両削除副作用の記録先へ結び付けます。
    /// - Parameter sessions: 履歴取得時に返す接続セッション。
    init(sessions: [ConnectionSession]) { storedSessions = sessions }

    /// テスト対象外のセッション保存を副作用なしで受理します。
    ///
    /// 責務: 1件のセッション保存要求をテスト用の無操作として完了します。
    func save(_ session: ConnectionSession) throws {}

    /// 固定済み接続セッションを返します。
    ///
    /// 責務: 1件のアカウント履歴要求へ注入済みセッション一覧を返します。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        readCount += 1
        return storedSessions
    }

    /// 現在端末のセッション削除を記録します。
    ///
    /// 責務: 1件のローカル削除要求を発生順イベントへ変換します。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) throws {
        events.append(.local(sessionID))
    }

    /// テスト対象外の転送要求へ固定 Digest を返します。
    ///
    /// 責務: 1件の転送要求を外部通信なしで完了します。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String { "digest" }

    /// テスト対象外の転送取得へ空配列を返します。
    ///
    /// 責務: 1件の転送取得要求を空結果として完了します。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] { [] }

    /// テスト対象外の受領証公開を副作用なしで受理します。
    ///
    /// 責務: 1件の受領証公開要求を外部通信なしで完了します。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// テスト対象外の受領証取得へ空配列を返します。
    ///
    /// 責務: 1件の受領証取得要求を空結果として完了します。
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] { [] }

    /// テスト対象外の削除マーカー取得へ空集合を返します。
    ///
    /// 責務: 1件の削除マーカー取得要求を空結果として完了します。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> { [] }

    /// CloudKit セッション削除を記録します。
    ///
    /// 責務: 1件の全端末削除要求を発生順イベントへ変換します。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {
        events.append(.cloud(sessionID))
    }

    /// テスト対象外のアカウント全削除を副作用なしで受理します。
    ///
    /// 責務: 1件のアカウント全削除要求を外部通信なしで完了します。
    func deleteAll(for accountIdentifier: String) async throws {}

    /// テスト対象外の車両一覧取得へ空配列を返します。
    ///
    /// 責務: 1件の車両一覧要求を空結果として完了します。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] { [] }

    /// テスト対象外の全車両一覧取得へ空配列を返します。
    ///
    /// 責務: 1件の全車両一覧要求を空結果として完了します。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] { [] }

    /// テスト対象外の車両保存を副作用なしで受理します。
    ///
    /// 責務: 1件の車両保存要求を外部通信なしで完了します。
    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {}

    /// テスト対象外の置換を副作用なしで受理します。
    ///
    /// 責務: 1件の置換要求を外部通信なしで完了します。
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {}

    /// 車両プロフィール削除を記録します。
    ///
    /// 責務: 1件の車両削除要求を発生順イベントへ変換します。
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        events.append(.vehicle(id))
    }

    /// テスト対象外の全車両削除を副作用なしで受理します。
    ///
    /// 責務: 1件の全削除要求を外部通信なしで完了します。
    func deleteAllVehicles(for accountIdentifier: String) async throws {}
}
