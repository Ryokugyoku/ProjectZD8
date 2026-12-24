import Foundation
import ZD8Domain

/// 製品用セッションDBを準備できない場合に明示的失敗を返します。
struct UnavailableConnectionSessionRepository:
    ConnectionSessionRepository,
    ObservedVINConnectionSessionRepository,
    VehicleUnknownConnectionSessionRepository,
    ConnectionSessionRawLogRepository,
    ConnectionSessionErasureRepository,
    AccountConnectionSessionErasureRepository,
    ConnectionSessionAcquisitionRepository,
    ConnectionSessionAcquisitionBatchRepository,
    ConnectionSessionAcquisitionTerminationRepository {
    /// 保存先利用不能を返します。
    ///
    /// 責務: セッション保存要求を利用不能エラーとして失敗させます。
    /// - Parameter session: 保存できない接続セッション。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func save(_ session: ConnectionSession) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 保存先利用不能を返します。
    ///
    /// 責務: セッション取得要求を利用不能エラーとして失敗させます。
    /// - Parameter accountIdentifier: 取得できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func sessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// アカウント単位の運転データ削除を利用不能として失敗させます。
    ///
    /// 責務: 1件のアカウント削除要求を明示的な保存先利用不能へ変換します。
    /// - Parameter accountIdentifier: 削除できないAppleアカウント識別子。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func deleteSessions(for accountIdentifier: String) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// セッション単位の物理削除を利用不能として失敗させます。
    ///
    /// 責務: 1件のセッション物理削除要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - sessionID: 削除できないセッションID。
    ///   - accountIdentifier: 利用不能な保存先のAppleアカウント識別子。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func deleteSession(
        _ sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) throws {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 保存先利用不能を返します。
    ///
    /// 責務: 観測VIN付き未紐付けセッションの取得要求を利用不能エラーとして失敗させます。
    /// - Parameter accountIdentifier: 取得できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func unassignedSessionsWithObservedVIN(for accountIdentifier: String) throws -> [ConnectionSession] {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 保存先利用不能を返します。
    ///
    /// 責務: 観測VINによる車両紐付け要求を利用不能エラーとして失敗させます。
    /// - Parameters:
    ///   - vehicle: 設定できない登録車両。
    ///   - observedVIN: 照合できない観測VIN。
    ///   - accountIdentifier: 更新できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func assignVehicle(
        _ vehicle: ConnectionSessionVehicle,
        toUnassignedSessionsWithObservedVIN observedVIN: String,
        for accountIdentifier: String
    ) throws -> Int {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 保存先利用不能を返します。
    ///
    /// 責務: 車両不明ログの取得要求を利用不能エラーとして失敗させます(空の一覧に潰しません)。
    /// - Parameter accountIdentifier: 取得できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func vehicleUnknownSessions(for accountIdentifier: String) throws -> [ConnectionSession] {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 保存先利用不能を返します。
    ///
    /// 責務: 車両不明ログへの車両紐付け要求を利用不能エラーとして失敗させます。
    /// - Parameters:
    ///   - vehicle: 設定できない登録車両。
    ///   - sessionIDs: 紐付けできないセッションのID。
    ///   - accountIdentifier: 更新できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func assignVehicle(
        _ vehicle: ConnectionSessionVehicle,
        toVehicleUnknownSessions sessionIDs: [ConnectionSessionID],
        for accountIdentifier: String
    ) throws -> Int {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 走行KPI保存を利用不能として失敗させます。
    ///
    /// 責務: 走行KPIの保存要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - kpi: 保存できない走行KPI。
    ///   - sessionID: 更新できないセッションID。
    ///   - accountIdentifier: 更新できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func saveDrivingKPI(
        _ kpi: ConnectionSessionDrivingKPI,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        throw ConnectionSessionRepositoryError.unavailable
    }

    /// 取得負荷要約保存を利用不能として失敗させます。
    ///
    /// 責務: 取得負荷要約の保存要求を明示的な保存先利用不能へ変換します。
    /// - Parameters:
    ///   - summary: 保存できない取得負荷要約。
    ///   - sessionID: 更新できないセッションID。
    ///   - accountIdentifier: 更新できないAppleアカウント識別子。
    /// - Returns: この実装は値を返しません。
    /// - Throws: 常に `ConnectionSessionRepositoryError.unavailable`。
    func saveAcquisitionLoadSummary(
        _ summary: ConnectionSessionAcquisitionLoadSummary,
        for sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) throws -> ConnectionSession? {
        throw ConnectionSessionRepositoryError.unavailable
    }
}
