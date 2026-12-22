import Foundation
import ZD8Domain

/// 車両の解析専用設定（オイル熱負荷しきい値・トランスミッション/ギア比）を検証し、専用パッチ経路で永続化するユースケースです。
@MainActor
struct UpdateVehicleAnalysisPreferencesUseCase {
    /// 入力検証で検出されるエラーです。
    nonisolated enum ValidationError: Error, Equatable, Sendable {
        /// オイル熱負荷しきい値の温度値または大小関係が不正です。
        case invalidOilThermalProfile
        /// トランスミッション設定のギア比・ファイナル比・タイヤ外周長が不正です。
        case invalidTransmissionProfile
    }

    /// 車両管理の専用パッチ保存を呼び出す境界です。
    private let preferencesPort: any AnalysisVehiclePreferencesPort

    /// 永続化ポートを注入して生成します。
    ///
    /// 責務: 解析設定の入力検証と専用パッチ更新ポートの呼び出し境界を固定します。
    /// - Parameter preferencesPort: 車両解析設定パッチ更新ポート。
    init(preferencesPort: any AnalysisVehiclePreferencesPort) {
        self.preferencesPort = preferencesPort
    }

    /// 指定車両の解析専用設定全体を検証して保存します。
    ///
    /// 責務: 設定値妥当性を検証した上で保存ポートへ委譲し、失敗時はエラーを送出して UI 先行更新を防ぎます。
    /// - Parameters:
    ///   - vehicleID: 更新対象の車両識別子。
    ///   - preferences: 保存する解析専用設定。
    /// - Returns: 保存が完了した最新の `VehicleProfile`。
    func execute(
        vehicleID: VehicleID,
        preferences: VehicleAnalysisPreferences
    ) async throws -> VehicleProfile {
        try Task.checkCancellation()
        try Self.validate(preferences)
        return try await preferencesPort.updatePreferences(preferences, for: vehicleID)
    }

    /// 既存のトランスミッション設定を維持したままオイル熱負荷しきい値だけを更新保存します。
    ///
    /// 責務: オイルしきい値の部分変更時に他設定項目を欠落させずパッチ保存します。
    /// - Parameters:
    ///   - oilProfile: 新しいオイル熱負荷しきい値（`nil` で自動プリセットへ戻します）。
    ///   - vehicleID: 更新対象の車両識別子。
    ///   - basePreferences: 現在の解析専用設定。
    /// - Returns: 保存が完了した最新の `VehicleProfile`。
    func updateOilThermalProfile(
        _ oilProfile: OilThermalThresholdProfile?,
        for vehicleID: VehicleID,
        basePreferences: VehicleAnalysisPreferences?
    ) async throws -> VehicleProfile {
        let merged = VehicleAnalysisPreferences(
            oilThermalProfile: oilProfile,
            transmissionProfile: basePreferences?.transmissionProfile
        )
        return try await execute(vehicleID: vehicleID, preferences: merged)
    }

    /// 既存のオイル熱負荷しきい値を維持したままトランスミッション設定だけを更新保存します。
    ///
    /// 責務: 駆動・ギア比の部分変更時にオイル設定項目を欠落させずパッチ保存します。
    /// - Parameters:
    ///   - transmissionProfile: 新しいトランスミッション設定（`nil` で自動推定へ戻します）。
    ///   - vehicleID: 更新対象の車両識別子。
    ///   - basePreferences: 現在の解析専用設定。
    /// - Returns: 保存が完了した最新の `VehicleProfile`。
    func updateTransmissionProfile(
        _ transmissionProfile: TransmissionAnalysisProfile?,
        for vehicleID: VehicleID,
        basePreferences: VehicleAnalysisPreferences?
    ) async throws -> VehicleProfile {
        let merged = VehicleAnalysisPreferences(
            oilThermalProfile: basePreferences?.oilThermalProfile,
            transmissionProfile: transmissionProfile
        )
        return try await execute(vehicleID: vehicleID, preferences: merged)
    }

    /// `VehicleAnalysisPreferences` 内の物理的整合性を検証します。
    ///
    /// 責務: 非有限値や逆転しきい値・非正のギア比が永続化されないよう事前に弾きます。
    nonisolated static func validate(_ preferences: VehicleAnalysisPreferences) throws {
        if let oil = preferences.oilThermalProfile {
            try validateOilThermal(oil)
        }
        if let transmission = preferences.transmissionProfile {
            try validateTransmission(transmission)
        }
    }

    /// オイル熱負荷しきい値設定の妥当性を検証します。
    ///
    /// 責務: 有限値であることおよび注意温度がシビア温度未満であることを確かめます。
    private nonisolated static func validateOilThermal(_ oil: OilThermalThresholdProfile) throws {
        let values = [oil.warningTemperatureCelsius, oil.severeTemperatureCelsius, oil.coldRunThresholdCelsius]
        guard values.allSatisfy(\.isFinite), oil.warningTemperatureCelsius < oil.severeTemperatureCelsius else {
            throw ValidationError.invalidOilThermalProfile
        }
    }

    /// トランスミッション解析設定の妥当性を検証します。
    ///
    /// 責務: ファイナル比・タイヤ外周長・各ギア比が有限正値であることを確かめます。
    private nonisolated static func validateTransmission(_ transmission: TransmissionAnalysisProfile) throws {
        if let finalDrive = transmission.finalDriveRatio, !isValidPositive(finalDrive) {
            throw ValidationError.invalidTransmissionProfile
        }
        if let tire = transmission.tireCircumferenceMeters, !isValidPositive(tire) {
            throw ValidationError.invalidTransmissionProfile
        }
        guard transmission.gearRatios.allSatisfy(isValidPositive) else {
            throw ValidationError.invalidTransmissionProfile
        }
    }

    /// 数値が有限かつ正値であるかを判定します。
    ///
    /// 責務: NaN・無限大・0 以下を除外します。
    private nonisolated static func isValidPositive(_ value: Double) -> Bool {
        value.isFinite && value > 0
    }
}
