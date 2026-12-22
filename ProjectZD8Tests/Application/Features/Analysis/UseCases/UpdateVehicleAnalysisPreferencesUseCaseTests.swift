import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `UpdateVehicleAnalysisPreferencesUseCase` の検証規則と部分パッチ・エラー伝播を検証します。
@MainActor
final class UpdateVehicleAnalysisPreferencesUseCaseTests: XCTestCase {
    /// オイル設定のみ・ミッション設定のみの更新時に他方設定が保持され、ポートへ渡されることを検証します。
    ///
    /// 責務: 部分更新時の設定非消失と正常返却を確認します。
    func testPartialUpdatesPreserveExistingOtherPreferenceField() async throws {
        let vehicleID = VehicleID()
        let port = AnalysisVehiclePreferencesPortSpy()
        let useCase = UpdateVehicleAnalysisPreferencesUseCase(preferencesPort: port)

        let initialTransmission = TransmissionAnalysisProfile(mode: .cvt, presetCode: "CVT-A")
        let initialOil = OilThermalThresholdProfile.preset(for: .highViscosity)
        let base = VehicleAnalysisPreferences(
            oilThermalProfile: initialOil,
            transmissionProfile: initialTransmission
        )

        let newOil = OilThermalThresholdProfile(
            warningTemperatureCelsius: 122,
            severeTemperatureCelsius: 132,
            coldRunThresholdCelsius: 72,
            sourcePresetKind: .custom
        )
        _ = try await useCase.updateOilThermalProfile(newOil, for: vehicleID, basePreferences: base)
        XCTAssertEqual(port.recordedPreferences.last?.oilThermalProfile, newOil)
        XCTAssertEqual(port.recordedPreferences.last?.transmissionProfile, initialTransmission)

        let newTransmission = TransmissionAnalysisProfile(
            mode: .stepped,
            finalDriveRatio: 4.3,
            gearRatios: [3.6, 2.2, 1.5, 1.2, 1.0],
            tireCircumferenceMeters: 1.95
        )
        _ = try await useCase.updateTransmissionProfile(newTransmission, for: vehicleID, basePreferences: base)
        XCTAssertEqual(port.recordedPreferences.last?.oilThermalProfile, initialOil)
        XCTAssertEqual(port.recordedPreferences.last?.transmissionProfile, newTransmission)
    }

    /// 逆転した温度しきい値や非正のギア比・ファイナル比が保存前に拒否されることを検証します。
    ///
    /// 責務: `ValidationError` 送出時に永続化ポートが呼ばれないことを確認します。
    func testValidationRejectsInvalidOilThresholdsAndGearRatiosWithoutCallingPort() async throws {
        let vehicleID = VehicleID()
        let port = AnalysisVehiclePreferencesPortSpy()
        let useCase = UpdateVehicleAnalysisPreferencesUseCase(preferencesPort: port)

        let invalidOil = OilThermalThresholdProfile(
            warningTemperatureCelsius: 130,
            severeTemperatureCelsius: 120,
            coldRunThresholdCelsius: 70,
            sourcePresetKind: .custom
        )
        do {
            _ = try await useCase.updateOilThermalProfile(invalidOil, for: vehicleID, basePreferences: nil)
            XCTFail("注意温度 >= シビア温度は拒否されるべきです")
        } catch let error as UpdateVehicleAnalysisPreferencesUseCase.ValidationError {
            XCTAssertEqual(error, .invalidOilThermalProfile)
        }

        let invalidRatios = TransmissionAnalysisProfile(
            mode: .stepped,
            finalDriveRatio: 4.1,
            gearRatios: [3.6, 0.0, 1.5]
        )
        do {
            _ = try await useCase.updateTransmissionProfile(invalidRatios, for: vehicleID, basePreferences: nil)
            XCTFail("0以下のギア比は拒否されるべきです")
        } catch let error as UpdateVehicleAnalysisPreferencesUseCase.ValidationError {
            XCTAssertEqual(error, .invalidTransmissionProfile)
        }

        let invalidFinal = TransmissionAnalysisProfile(
            mode: .stepped,
            finalDriveRatio: -1.0,
            gearRatios: [3.6]
        )
        do {
            _ = try await useCase.updateTransmissionProfile(invalidFinal, for: vehicleID, basePreferences: nil)
            XCTFail("非正ファイナル比は拒否されるべきです")
        } catch let error as UpdateVehicleAnalysisPreferencesUseCase.ValidationError {
            XCTAssertEqual(error, .invalidTransmissionProfile)
        }

        let invalidTire = TransmissionAnalysisProfile(
            mode: .stepped,
            tireCircumferenceMeters: .nan
        )
        do {
            _ = try await useCase.updateTransmissionProfile(invalidTire, for: vehicleID, basePreferences: nil)
            XCTFail("非有限タイヤ外周長は拒否されるべきです")
        } catch let error as UpdateVehicleAnalysisPreferencesUseCase.ValidationError {
            XCTAssertEqual(error, .invalidTransmissionProfile)
        }

        XCTAssertTrue(port.recordedPreferences.isEmpty)
    }

    /// ポート側の保存エラーが握りつぶされずそのまま上位へ伝播することを検証します。
    func testPortErrorPropagatesWithoutSwallowing() async throws {
        enum StubError: Error { case persistFailed }
        let port = AnalysisVehiclePreferencesPortSpy()
        port.error = StubError.persistFailed
        let useCase = UpdateVehicleAnalysisPreferencesUseCase(preferencesPort: port)

        do {
            _ = try await useCase.execute(vehicleID: VehicleID(), preferences: VehicleAnalysisPreferences())
            XCTFail("ポートエラーはそのまま伝播すべきです")
        } catch StubError.persistFailed {
            // 期待通り
        }
    }
}

@MainActor
private final class AnalysisVehiclePreferencesPortSpy: AnalysisVehiclePreferencesPort {
    var recordedPreferences: [VehicleAnalysisPreferences] = []
    var error: Error?

    func updatePreferences(
        _ preferences: VehicleAnalysisPreferences,
        for vehicleID: VehicleID
    ) async throws -> VehicleProfile {
        if let error { throw error }
        recordedPreferences.append(preferences)
        return VehicleProfile(
            id: vehicleID,
            vin: "JF1ZD8TEST0000099",
            name: "BRZ",
            analysisPreferences: preferences
        )
    }
}
