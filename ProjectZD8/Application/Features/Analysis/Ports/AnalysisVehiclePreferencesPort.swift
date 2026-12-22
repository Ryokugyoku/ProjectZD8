import Foundation
import ZD8Domain

/// 解析機能から車両の解析専用設定（オイル熱負荷しきい値・駆動ミッション設定）を非破壊パッチ保存するポートです。
@MainActor
protocol AnalysisVehiclePreferencesPort: Sendable {
    /// 指定車両の解析専用設定のみをパッチ保存し、保存後の最新車両プロフィールを返します。
    ///
    /// 責務: ガレージ編集中のドラフトを破壊せずにローカル保存と端末間同期を行い、失敗時はエラーを送出します。
    /// - Parameters:
    ///   - preferences: 保存する解析専用設定。
    ///   - vehicleID: 更新対象の車両識別子。
    /// - Returns: 保存が完了した最新の `VehicleProfile`。
    func updatePreferences(
        _ preferences: VehicleAnalysisPreferences,
        for vehicleID: VehicleID
    ) async throws -> VehicleProfile
}
