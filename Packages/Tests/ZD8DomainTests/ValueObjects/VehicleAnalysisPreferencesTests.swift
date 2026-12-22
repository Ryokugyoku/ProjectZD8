import Foundation
import XCTest
@testable import ZD8Domain

/// `VehicleAnalysisPreferences` 関連値オブジェクトの `Codable` 互換性と `VehicleProfile` の後方互換性を検証します。
final class VehicleAnalysisPreferencesTests: XCTestCase {
    /// 旧 `VehicleProfile` JSON スキーマを模擬した最小契約です。
    private struct LegacyVehicleProfileSnapshot: Codable, Equatable {
        let id: VehicleID
        let vin: String
        let obdIdentifier: String?
        let name: String
        let manufacturer: String
        let engineModel: String
        let powertrain: VehiclePowertrainKind
        let energySources: [VehicleEnergySource]
        let tankCapacityLiters: Double?
        let modelYear: Int?
        let note: String
        let photoData: Data?
        let isDefault: Bool
        let updatedAt: Date
        let deletedAt: Date?
    }

    /// `VehicleAnalysisPreferences` の空判定と各ネスト設定の `Codable` 往復・等価性を検証します。
    ///
    /// 責務: `isEmpty` の境界、およびオイル熱負荷・ミッション設定を含む往復符号化が完全一致することを確かめます。
    func testPreferencesIsEmptyAndCodableRoundTrip() throws {
        let empty = VehicleAnalysisPreferences()
        XCTAssertTrue(empty.isEmpty)

        let oilOnly = VehicleAnalysisPreferences(oilThermalProfile: .standard)
        XCTAssertFalse(oilOnly.isEmpty)

        let txOnly = VehicleAnalysisPreferences(
            transmissionProfile: TransmissionAnalysisProfile(mode: .cvt)
        )
        XCTAssertFalse(txOnly.isEmpty)

        let full = VehicleAnalysisPreferences(
            oilThermalProfile: OilThermalThresholdProfile(
                warningTemperatureCelsius: 118.0,
                severeTemperatureCelsius: 128.0,
                coldRunThresholdCelsius: 68.0,
                sourcePresetKind: .custom
            ),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .stepped,
                finalDriveRatio: 4.1,
                gearRatios: [3.626, 2.188, 1.541, 1.213, 1.0, 0.767],
                tireCircumferenceMeters: 1.98,
                presetCode: "ZD8-MT6"
            )
        )
        XCTAssertFalse(full.isEmpty)

        let data = try JSONEncoder().encode(full)
        let decoded = try JSONDecoder().decode(VehicleAnalysisPreferences.self, from: data)
        XCTAssertEqual(decoded, full)
        XCTAssertNotEqual(decoded, empty)
    }

    /// `OilThermalThresholdProfile` の全プリセット値と `Codable` 往復および種別キーを検証します。
    ///
    /// 責務: 5 種のプリセット温度境界・ローカライズキー・往復復号の整合性を確かめます。
    func testOilThermalThresholdProfilePresetsAndRoundTrip() throws {
        let expectations: [(OilThermalPresetKind, Double, Double, Double)] = [
            (.standard, 115.0, 125.0, 70.0),
            (.lowViscosity, 110.0, 120.0, 65.0),
            (.highViscosity, 120.0, 130.0, 75.0),
            (.heavyDuty, 125.0, 135.0, 75.0),
            (.custom, 115.0, 125.0, 70.0)
        ]

        for (kind, warning, severe, cold) in expectations {
            let preset = OilThermalThresholdProfile.preset(for: kind)
            XCTAssertEqual(preset.warningTemperatureCelsius, warning)
            XCTAssertEqual(preset.severeTemperatureCelsius, severe)
            XCTAssertEqual(preset.coldRunThresholdCelsius, cold)
            XCTAssertEqual(preset.sourcePresetKind, kind)
            XCTAssertEqual(kind.localizationKey, "analysis.thermal.preset.\(kind.rawValue)")

            let decoded = try JSONDecoder().decode(
                OilThermalThresholdProfile.self,
                from: JSONEncoder().encode(preset)
            )
            XCTAssertEqual(decoded, preset)
        }
    }

    /// `TransmissionAnalysisProfile` の欠損キー補完と往復 `Codable` およびモードキーを検証します。
    ///
    /// 責務: 任意キーが欠損した JSON から復号した際に `mode == .auto` と `gearRatios == []` で安全に補完されることを確かめます。
    func testTransmissionProfileMissingKeysFallbackAndRoundTrip() throws {
        let emptyJSON = Data("{}".utf8)
        let fromEmpty = try JSONDecoder().decode(TransmissionAnalysisProfile.self, from: emptyJSON)
        XCTAssertEqual(fromEmpty.mode, .auto)
        XCTAssertEqual(fromEmpty.gearRatios, [])
        XCTAssertNil(fromEmpty.finalDriveRatio)
        XCTAssertNil(fromEmpty.tireCircumferenceMeters)
        XCTAssertNil(fromEmpty.presetCode)

        let partialJSON = Data("{\"finalDriveRatio\":4.3,\"presetCode\":\"CUSTOM\"}".utf8)
        let fromPartial = try JSONDecoder().decode(TransmissionAnalysisProfile.self, from: partialJSON)
        XCTAssertEqual(fromPartial.mode, .auto)
        XCTAssertEqual(fromPartial.gearRatios, [])
        XCTAssertEqual(fromPartial.finalDriveRatio, 4.3)
        XCTAssertEqual(fromPartial.presetCode, "CUSTOM")

        for selection in TransmissionKindSelection.allCases {
            XCTAssertEqual(
                selection.localizationKey,
                "analysis.drivetrain.transmission_mode.\(selection.rawValue)"
            )
        }

        let original = TransmissionAnalysisProfile(
            mode: .stepped,
            finalDriveRatio: 4.1,
            gearRatios: [3.626, 2.188, 1.541],
            tireCircumferenceMeters: 1.98,
            presetCode: "ZD8-MT6"
        )
        let decoded = try JSONDecoder().decode(
            TransmissionAnalysisProfile.self,
            from: JSONEncoder().encode(original)
        )
        XCTAssertEqual(decoded, original)
    }

    /// `VehicleProfile` が旧 JSON（`analysisPreferences` キーなし）を後方互換で復号できることを検証します。
    ///
    /// 責務: `analysisPreferences` を持たない既存保存 JSON から `analysisPreferences == nil` として正常復号されることを確かめます。
    func testVehicleProfileDecodesLegacyJSONWithoutAnalysisPreferences() throws {
        let baseline = try makeVehicleProfile(preferences: nil)
        var jsonObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(baseline)) as? [String: Any]
        )
        jsonObject.removeValue(forKey: "analysisPreferences")
        XCTAssertNil(jsonObject["analysisPreferences"])

        let legacyData = try JSONSerialization.data(withJSONObject: jsonObject)
        let decoded = try JSONDecoder().decode(VehicleProfile.self, from: legacyData)

        XCTAssertEqual(decoded, baseline)
        XCTAssertNil(decoded.analysisPreferences)

        var explicitNullObject = jsonObject
        explicitNullObject["analysisPreferences"] = NSNull()
        let decodedNull = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONSerialization.data(withJSONObject: explicitNullObject)
        )
        XCTAssertEqual(decodedNull, baseline)
        XCTAssertNil(decodedNull.analysisPreferences)
    }

    /// `VehicleProfile` の新 JSON 往復復号および未知キー・新旧双方向互換を検証します。
    ///
    /// 責務: `analysisPreferences` 付きの往復一致、未知キー無視、および新 JSON を旧スキーマで復号できる逆互換性を確かめます。
    func testVehicleProfileNewJSONRoundTripUnknownKeysAndBidirectionalCompatibility() throws {
        let preferences = VehicleAnalysisPreferences(
            oilThermalProfile: .preset(for: .highViscosity),
            transmissionProfile: TransmissionAnalysisProfile(
                mode: .stepped,
                finalDriveRatio: 4.1,
                gearRatios: [3.626, 2.188, 1.541, 1.213, 1.0, 0.767],
                tireCircumferenceMeters: 1.98,
                presetCode: "ZD8-MT6"
            )
        )
        let profile = try makeVehicleProfile(preferences: preferences)
        let encodedData = try JSONEncoder().encode(profile)

        let decodedNew = try JSONDecoder().decode(VehicleProfile.self, from: encodedData)
        XCTAssertEqual(decodedNew, profile)
        XCTAssertEqual(decodedNew.analysisPreferences, preferences)

        // 新 JSON を旧スキーマが未知キー無視で安全に復号できること（新→旧互換の逆検証）
        let decodedByLegacySchema = try JSONDecoder().decode(LegacyVehicleProfileSnapshot.self, from: encodedData)
        XCTAssertEqual(decodedByLegacySchema.id, profile.id)
        XCTAssertEqual(decodedByLegacySchema.vin, profile.vin)
        XCTAssertEqual(decodedByLegacySchema.name, profile.name)
        XCTAssertEqual(decodedByLegacySchema.updatedAt, profile.updatedAt)

        // 将来追加される未知キーを含む JSON を現在の `VehicleProfile` が問題なく復号できること
        var objectWithUnknown = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encodedData) as? [String: Any]
        )
        objectWithUnknown["futureSchemaVersion"] = 99
        objectWithUnknown["futureNestedMetadata"] = ["flag": true]
        let decodedFromUnknown = try JSONDecoder().decode(
            VehicleProfile.self,
            from: JSONSerialization.data(withJSONObject: objectWithUnknown)
        )
        XCTAssertEqual(decodedFromUnknown, profile)
    }

    /// 必須フィールド欠損時に `VehicleProfile` の復号失敗が維持されることを検証します。
    ///
    /// 責務: `analysisPreferences` 任意化により既存必須キー（`vin`, `name`, `powertrain`, `energySources`, `updatedAt`）の厳格性が緩まないことを確かめます。
    func testVehicleProfileDecodeStillFailsWhenRequiredFieldsMissing() throws {
        let profile = try makeVehicleProfile(preferences: VehicleAnalysisPreferences(oilThermalProfile: .standard))
        let baseObject = try XCTUnwrap(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(profile)) as? [String: Any]
        )

        let requiredKeys = [
            "id", "vin", "name", "manufacturer", "engineModel",
            "powertrain", "energySources", "note", "isDefault", "updatedAt"
        ]
        for requiredKey in requiredKeys {
            var mutated = baseObject
            mutated.removeValue(forKey: requiredKey)
            let data = try JSONSerialization.data(withJSONObject: mutated)
            XCTAssertThrowsError(try JSONDecoder().decode(VehicleProfile.self, from: data)) { error in
                guard case DecodingError.keyNotFound = error else {
                    return XCTFail("Expected keyNotFound for missing '\(requiredKey)', got \(error)")
                }
            }
        }
    }

    /// テスト用の再現可能な車両プロフィールを生成します。
    ///
    /// 責務: 固定値を持つ比較可能な `VehicleProfile` を構築します。
    private func makeVehicleProfile(preferences: VehicleAnalysisPreferences?) throws -> VehicleProfile {
        VehicleProfile(
            id: VehicleID(rawValue: try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000010"))),
            vin: "JF1ZN8A80N0000001",
            obdIdentifier: nil,
            name: "ZD8 BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.0,
            modelYear: 2022,
            note: "Phase 1 互換性テスト",
            isDefault: true,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            deletedAt: nil,
            analysisPreferences: preferences
        )
    }
}
