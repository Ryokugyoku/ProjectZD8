import Foundation

/// 車両プロフィールに付帯する解析専用のユーザー手動設定です。
nonisolated public struct VehicleAnalysisPreferences: Equatable, Codable, Sendable {
    /// オイル熱負荷・未暖気判定のユーザー設定しきい値です。未設定なら自動プリセットを使用します。
    public var oilThermalProfile: OilThermalThresholdProfile?
    /// トランスミッション種別・ギア比のユーザー設定です。未設定なら自動推定を使用します。
    public var transmissionProfile: TransmissionAnalysisProfile?

    /// 解析専用設定が空（すべて未設定）かどうかを返します。
    public var isEmpty: Bool {
        oilThermalProfile == nil && transmissionProfile == nil
    }

    /// 車両の解析専用設定を生成します。
    ///
    /// 責務: オイル熱負荷しきい値と駆動・ミッション解析設定をひとまとめに保持します。
    /// - Parameters:
    ///   - oilThermalProfile: オイル熱負荷しきい値設定。
    ///   - transmissionProfile: トランスミッション解析設定。
    public init(
        oilThermalProfile: OilThermalThresholdProfile? = nil,
        transmissionProfile: TransmissionAnalysisProfile? = nil
    ) {
        self.oilThermalProfile = oilThermalProfile
        self.transmissionProfile = transmissionProfile
    }
}
