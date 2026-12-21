import ZD8Domain
/// GRDB を開けない場合に失敗を明示する車両保存境界です。
@MainActor
struct UnavailableVehicleRepository: VehicleRepository {
    /// 読込不能を返します。
    ///
    /// 責務: 車両一覧の利用不能状態を読込失敗として保持します。
    /// - Parameter accountIdentifier: 読込を試みたアカウント識別子。
    /// - Returns: 正常値は返しません。
    /// - Throws: 常に `VehicleRepositoryError.unavailable`。
    func loadVehicles(for accountIdentifier: String) async throws -> [VehicleProfile] {
        throw VehicleRepositoryError.unavailable
    }

    /// 全件読込不能を返します。
    ///
    /// 責務: 墓石を含む全車両読込の利用不能状態を失敗として保持します。
    /// - Parameter accountIdentifier: 読込を試みたアカウント識別子。
    /// - Returns: 正常値は返しません。
    /// - Throws: 常に `VehicleRepositoryError.unavailable`。
    func allVehiclesIncludingDeleted(for accountIdentifier: String) async throws -> [VehicleProfile] {
        throw VehicleRepositoryError.unavailable
    }

    /// 保存不能を返します。
    ///
    /// 責務: 車両保存の利用不能状態を保存失敗として保持します。
    /// - Parameters:
    ///   - vehicle: 保存を試みた車両プロフィール。
    ///   - accountIdentifier: 保存を試みたアカウント識別子。
    /// - Throws: 常に `VehicleRepositoryError.unavailable`。
    func saveVehicle(_ vehicle: VehicleProfile, for accountIdentifier: String) async throws {
        throw VehicleRepositoryError.unavailable
    }

    /// 一括保存不能を返します。
    ///
    /// 責務: 車両集合の利用不能状態を一括保存失敗として保持します。
    /// - Parameters:
    ///   - vehicles: 保存を試みた車両集合。
    ///   - accountIdentifier: 保存を試みたアカウント識別子。
    /// - Throws: 常に `VehicleRepositoryError.unavailable`。
    func replaceAll(_ vehicles: [VehicleProfile], for accountIdentifier: String) async throws {
        throw VehicleRepositoryError.unavailable
    }

    /// 削除不能を返します。
    ///
    /// 責務: 車両墓石削除の利用不能状態を削除失敗として保持します。
    /// - Parameters:
    ///   - id: 削除を試みた車両ID。
    ///   - accountIdentifier: 削除を試みたアカウント識別子。
    /// - Throws: 常に `VehicleRepositoryError.unavailable`。
    func deleteVehicle(id: VehicleID, for accountIdentifier: String) async throws {
        throw VehicleRepositoryError.unavailable
    }

    /// 全削除不能を返します。
    ///
    /// 責務: アカウント削除時の全車両物理削除を利用不能エラーとして送出します。
    /// - Parameter accountIdentifier: 削除を試みたアカウント識別子。
    /// - Throws: 常に `VehicleRepositoryError.unavailable`。
    func deleteAllVehicles(for accountIdentifier: String) async throws {
        throw VehicleRepositoryError.unavailable
    }
}
