import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleSpecificationDraftPatch` の非破壊プロフィール適用・ドラフト同期・動力整合規則を検証します。
final class VehicleSpecificationDraftPatchTests: XCTestCase {
    /// 空パッチでは `isEmpty` が `true` となり、`VehicleProfile` と `VehicleEditorDraft` が無変更であることを検証します。
    ///
    /// 責務: 採用項目 0 件のパッチ適用で一切の副作用が生じないことを確認します。
    func testEmptyPatchLeavesProfileAndDraftUnchanged() {
        let original = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "BRZ",
            manufacturer: "Subaru",
            engineModel: "FA24",
            modelCode: "ZD8"
        )
        let patch = VehicleSpecificationDraftPatch(
            adoptedFields: [],
            manufacturer: nil,
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrain: nil,
            energySources: nil,
            tankCapacityLiters: nil,
            modelYear: nil
        )

        XCTAssertTrue(patch.isEmpty)
        XCTAssertEqual(patch.applying(to: original), original)

        let draftBefore = VehicleEditorDraft(vehicle: original)
        var draftAfter = draftBefore
        patch.applying(to: &draftAfter)
        XCTAssertEqual(draftAfter, draftBefore)
    }

    /// 全 8 項目のパッチ適用時に全指定項目が反映され、保護対象メタデータが保持されることを検証します。
    ///
    /// 責務: `applying(to: VehicleProfile)` の全フィールド代入と非破壊保証を確認します。
    func testApplyingFullPatchToProfilePreservesProtectedProperties() {
        let prefs = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .heavyDuty))
        let dueDate = Date(timeIntervalSince1970: 1_900_000_000)
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let deletedAt = Date(timeIntervalSince1970: 1_750_000_000)
        let photo = Data([0x01, 0x02, 0x03])

        let original = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZN8A0000000002",
            obdIdentifier: "OBD-PRESERVED",
            name: "Old Name",
            manufacturer: "Old Make",
            engineModel: "Old Engine",
            powertrain: .other,
            energySources: [.other],
            tankCapacityLiters: 40,
            modelYear: 2018,
            note: "User Memo",
            photoData: photo,
            isDefault: true,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            analysisPreferences: prefs,
            modelCode: "OLD",
            inspectionDueDate: dueDate
        )
        let patch = VehicleSpecificationDraftPatch(
            adoptedFields: Set(VehicleSpecificationDiffPreview.Field.allCases),
            manufacturer: "Toyota",
            name: "GR86",
            modelCode: "ZN8",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50,
            modelYear: 2024
        )

        XCTAssertFalse(patch.isEmpty)
        let updated = patch.applying(to: original)

        XCTAssertEqual(updated.manufacturer, "Toyota")
        XCTAssertEqual(updated.name, "GR86")
        XCTAssertEqual(updated.modelCode, "ZN8")
        XCTAssertEqual(updated.engineModel, "FA24")
        XCTAssertEqual(updated.powertrain, .combustion)
        XCTAssertEqual(updated.energySources, [.gasolinePremium])
        XCTAssertEqual(updated.tankCapacityLiters, 50)
        XCTAssertEqual(updated.modelYear, 2024)
        XCTAssertEqual(updated.id, original.id)
        XCTAssertEqual(updated.vin, original.vin)
        XCTAssertEqual(updated.obdIdentifier, original.obdIdentifier)
        XCTAssertEqual(updated.note, original.note)
        XCTAssertEqual(updated.photoData, photo)
        XCTAssertEqual(updated.isDefault, true)
        XCTAssertEqual(updated.updatedAt, updatedAt)
        XCTAssertEqual(updated.deletedAt, deletedAt)
        XCTAssertEqual(updated.analysisPreferences, prefs)
        XCTAssertEqual(updated.inspectionDueDate, dueDate)
    }

    /// `modelCode` 採用時に `VehicleEditorDraft.modelCodeInput` が同期し、未採用時は手入力が維持されることを検証します。
    ///
    /// 責務: `applying(to: inout VehicleEditorDraft)` で `modelCodeInput`・`vinInput`・検査期限・写真・手入力項目が破壊されないことを確認します。
    func testApplyingToDraftSyncsModelCodeInputOnlyWhenAdopted() {
        let base = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "Manual Name",
            manufacturer: "",
            modelCode: "OLD-CODE",
            inspectionDueDate: Date(timeIntervalSince1970: 1_850_000_000)
        )
        var draftWithUnadoptedCode = VehicleEditorDraft(vehicle: base)
        draftWithUnadoptedCode.vinInput = "MANUAL-VIN"
        draftWithUnadoptedCode.modelCodeInput = "USER-TYPED-CODE"

        let manufacturerOnlyPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.manufacturer],
            manufacturer: "Subaru",
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrain: nil,
            energySources: nil,
            tankCapacityLiters: nil,
            modelYear: nil
        )
        manufacturerOnlyPatch.applying(to: &draftWithUnadoptedCode)
        XCTAssertEqual(draftWithUnadoptedCode.profile.manufacturer, "Subaru")
        XCTAssertEqual(draftWithUnadoptedCode.profile.name, "Manual Name")
        XCTAssertEqual(draftWithUnadoptedCode.modelCodeInput, "USER-TYPED-CODE")
        XCTAssertEqual(draftWithUnadoptedCode.vinInput, "MANUAL-VIN")
        XCTAssertTrue(draftWithUnadoptedCode.hasInspectionDueDate)

        let codeAdoptedPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.modelCode],
            manufacturer: nil,
            name: nil,
            modelCode: "3BA-ZD8",
            engineModel: nil,
            powertrain: nil,
            energySources: nil,
            tankCapacityLiters: nil,
            modelYear: nil
        )
        codeAdoptedPatch.applying(to: &draftWithUnadoptedCode)
        XCTAssertEqual(draftWithUnadoptedCode.profile.modelCode, "3BA-ZD8")
        XCTAssertEqual(draftWithUnadoptedCode.modelCodeInput, "3BA-ZD8")
    }

    /// 動力区分のみ変更した時、非適合なエネルギー源だけ正規化され、適合エネルギー源は保持されることを検証します。
    ///
    /// 責務: `powertrain != nil && energySources == nil` 時の `VehicleEnergySourcePolicy.normalizedSources` 適用分岐を網羅します。
    func testPowertrainPatchNormalizesIncompatibleEnergySourcesAndKeepsCompatibleOnes() {
        let incompatibleProfile = VehicleProfile(
            vin: "",
            name: "EV",
            powertrain: .combustion,
            energySources: [.gasolinePremium]
        )
        var incompatibleDraft = VehicleEditorDraft(vehicle: incompatibleProfile)
        let toBEVPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.powertrain],
            manufacturer: nil,
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrain: .batteryElectric,
            energySources: nil,
            tankCapacityLiters: nil,
            modelYear: nil
        )
        toBEVPatch.applying(to: &incompatibleDraft)
        XCTAssertEqual(incompatibleDraft.profile.powertrain, .batteryElectric)
        XCTAssertEqual(incompatibleDraft.profile.energySources, [.electricity])

        let compatibleProfile = VehicleProfile(
            vin: "",
            name: "Hybrid",
            powertrain: .combustion,
            energySources: [.gasolinePremium]
        )
        var compatibleDraft = VehicleEditorDraft(vehicle: compatibleProfile)
        let toHybridPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.powertrain],
            manufacturer: nil,
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrain: .hybrid,
            energySources: nil,
            tankCapacityLiters: nil,
            modelYear: nil
        )
        toHybridPatch.applying(to: &compatibleDraft)
        XCTAssertEqual(compatibleDraft.profile.powertrain, .hybrid)
        XCTAssertEqual(compatibleDraft.profile.energySources, [.gasolinePremium])
    }

    /// エネルギー源のみ採用時、現在の動力区分に不適合な値は正規化され適合値はそのまま反映されることを検証します。
    ///
    /// 責務: `powertrain == nil && energySources != nil` 時の `applying(to profile:)` と `applying(to draft:)` の整合性（L-2）を確認します。
    func testEnergySourcesOnlyPatchNormalizesIncompatibleValuesAcrossProfileAndDraft() {
        let combustionProfile = VehicleProfile(
            vin: "",
            name: "BRZ",
            powertrain: .combustion,
            energySources: [.gasolineRegular]
        )
        let incompatibleEnergyPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.energySources],
            manufacturer: nil,
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrain: nil,
            energySources: [.electricity],
            tankCapacityLiters: nil,
            modelYear: nil
        )
        let updatedProfile = incompatibleEnergyPatch.applying(to: combustionProfile)
        XCTAssertEqual(updatedProfile.powertrain, .combustion)
        XCTAssertEqual(updatedProfile.energySources, [.gasolinePremium])

        var combustionDraft = VehicleEditorDraft(vehicle: combustionProfile)
        incompatibleEnergyPatch.applying(to: &combustionDraft)
        XCTAssertEqual(combustionDraft.profile.energySources, [.gasolinePremium])

        let hybridProfile = VehicleProfile(
            vin: "",
            name: "Hybrid",
            powertrain: .hybrid,
            energySources: [.electricity]
        )
        let compatibleEnergyPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.energySources],
            manufacturer: nil,
            name: nil,
            modelCode: nil,
            engineModel: nil,
            powertrain: nil,
            energySources: [.gasolinePremium],
            tankCapacityLiters: nil,
            modelYear: nil
        )
        XCTAssertEqual(compatibleEnergyPatch.applying(to: hybridProfile).energySources, [.gasolinePremium])
    }
}
