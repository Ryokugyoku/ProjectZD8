import Foundation
import ZD8Domain

/// `VehicleManagementModel` の専用パッチ保存境界を `AnalysisVehiclePreferencesPort` として提供するアダプターです。
@MainActor
final class AnalysisVehiclePreferencesAdapter: AnalysisVehiclePreferencesPort {
    /// 車両管理モデルの弱参照提供クロージャです。
    private let vehicleManagement: @MainActor () -> VehicleManagementModel?

    /// 車両管理モデル参照を注入して生成します。
    ///
    /// 責務: `Analysis` 層が `VehicleManagementModel` 具象型へ直接依存せず専用パッチ更新を呼び出せるようにします。
    init(vehicleManagement: @escaping @MainActor () -> VehicleManagementModel?) {
        self.vehicleManagement = vehicleManagement
    }

    /// 指定車両の解析専用設定のみをパッチ保存します。
    ///
    /// 責務: 編集ドラフト非破壊の `updateAnalysisPreferences(_:for:)` へ処理を委譲します。
    func updatePreferences(
        _ preferences: VehicleAnalysisPreferences,
        for vehicleID: VehicleID
    ) async throws -> VehicleProfile {
        guard let model = vehicleManagement() else {
            throw VehicleAnalysisPreferencesUpdateError.missingAccount
        }
        return try await model.updateAnalysisPreferences(preferences, for: vehicleID)
    }
}
