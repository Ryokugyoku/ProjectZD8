import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleSpecificationDiffPreview` の既存値保護・出典判定・選択操作・非破壊パッチ生成を検証します。
final class VehicleSpecificationDiffPreviewTests: XCTestCase {
    /// 空欄項目のみ初期選択され、既存値あり項目は未選択、同一値項目は変更不要となることを検証します。
    ///
    /// 責務: 8 項目すべての比較区分（`fillEmpty` / `overwriteExisting` / `unchanged`）と初期 `isAdopted` を保証します。
    func testInitialSelectionProtectsExistingValuesAndClassifiesUnchangedFields() {
        let current = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "BRZ",
            manufacturer: "  Subaru  ",
            engineModel: "",
            powertrain: .hybrid,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.0,
            modelYear: 2022,
            modelCode: "   "
        )
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "GR86",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.00005,
            modelYear: 2024,
            sourceKind: .offlineCatalog,
            confidence: .high
        )

        let preview = VehicleSpecificationDiffPreview(currentProfile: current, suggestion: suggestion)
        let itemsByField = Dictionary(uniqueKeysWithValues: preview.items.map { ($0.field, $0) })

        XCTAssertEqual(itemsByField[.manufacturer]?.changeKind, .unchanged)
        XCTAssertEqual(itemsByField[.manufacturer]?.isAdopted, false)
        XCTAssertEqual(itemsByField[.manufacturer]?.hasDifference, false)

        XCTAssertEqual(itemsByField[.name]?.changeKind, .overwriteExisting)
        XCTAssertEqual(itemsByField[.name]?.isAdopted, false)
        XCTAssertEqual(itemsByField[.name]?.currentValue, .text("BRZ"))
        XCTAssertEqual(itemsByField[.name]?.suggestedValue, .text("GR86"))

        XCTAssertEqual(itemsByField[.modelCode]?.changeKind, .fillEmpty)
        XCTAssertEqual(itemsByField[.modelCode]?.isAdopted, true)
        XCTAssertNil(itemsByField[.modelCode]?.currentValue)

        XCTAssertEqual(itemsByField[.engineModel]?.changeKind, .fillEmpty)
        XCTAssertEqual(itemsByField[.engineModel]?.isAdopted, true)

        XCTAssertEqual(itemsByField[.powertrain]?.changeKind, .overwriteExisting)
        XCTAssertEqual(itemsByField[.powertrain]?.isAdopted, false)

        XCTAssertEqual(itemsByField[.energySources]?.changeKind, .unchanged)
        XCTAssertEqual(itemsByField[.energySources]?.isAdopted, false)

        XCTAssertEqual(itemsByField[.tankCapacityLiters]?.changeKind, .unchanged)
        XCTAssertEqual(itemsByField[.tankCapacityLiters]?.isAdopted, false)

        XCTAssertEqual(itemsByField[.modelYear]?.changeKind, .overwriteExisting)
        XCTAssertEqual(itemsByField[.modelYear]?.isAdopted, false)

        XCTAssertTrue(preview.hasAdoptableChanges)
        XCTAssertTrue(preview.hasAdoptedChanges)
        XCTAssertEqual(preview.adoptedFields, [.modelCode, .engineModel])
    }

    /// 数値・配列の未設定境界値と非有限値・空文字列の除外規則を検証します。
    ///
    /// 責務: `energySources` 空配列・`tankCapacityLiters` 非有限値・空白文字列が候補に出ず、未設定項目が初期採用されることを確認します。
    func testEmptyAndNonFiniteSuggestedValuesAreExcludedWhileMissingTargetsAreAdopted() {
        let current = VehicleProfile(
            vin: "",
            name: "BRZ",
            powertrain: .combustion,
            energySources: [],
            tankCapacityLiters: nil,
            modelYear: nil
        )
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "   ",
            name: nil,
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50.0,
            modelYear: 2024,
            sourceKind: .documentOCRRules,
            confidence: .medium
        )

        let preview = VehicleSpecificationDiffPreview(currentProfile: current, suggestion: suggestion)
        let fields = preview.items.map(\.field)
        XCTAssertEqual(fields, [.powertrain, .energySources, .tankCapacityLiters, .modelYear])
        XCTAssertEqual(preview.adoptedFields, [.energySources, .tankCapacityLiters, .modelYear])

        let nanSuggestion = VehicleSpecificationSuggestion(
            tankCapacityLiters: .nan,
            sourceKind: .offlineCatalog,
            confidence: .low
        )
        let nanPreview = VehicleSpecificationDiffPreview(currentProfile: current, suggestion: nanSuggestion)
        XCTAssertTrue(nanPreview.items.isEmpty)
        XCTAssertFalse(nanPreview.hasAdoptableChanges)
        XCTAssertFalse(nanPreview.hasAdoptedChanges)
    }

    /// 同一タンク容量と異なるタンク容量の比較境界、および既存エネルギー源の差異判定を検証します。
    ///
    /// 責務: `tankCapacityLiters` の差分閾値と `energySources` 上書き保護の分岐を確認します。
    func testTankCapacityThresholdAndEnergySourceDifferenceDetection() {
        let current = VehicleProfile(
            vin: "",
            name: "Car",
            energySources: [.gasolineRegular],
            tankCapacityLiters: 50.0
        )
        let suggestion = VehicleSpecificationSuggestion(
            energySources: [.gasolinePremium],
            tankCapacityLiters: 55.0,
            sourceKind: .offlineCatalog,
            confidence: .high
        )
        let preview = VehicleSpecificationDiffPreview(currentProfile: current, suggestion: suggestion)
        let byField = Dictionary(uniqueKeysWithValues: preview.items.map { ($0.field, $0) })

        XCTAssertEqual(byField[.energySources]?.changeKind, .overwriteExisting)
        XCTAssertEqual(byField[.energySources]?.isAdopted, false)
        XCTAssertEqual(byField[.tankCapacityLiters]?.changeKind, .overwriteExisting)
        XCTAssertEqual(byField[.tankCapacityLiters]?.isAdopted, false)
        XCTAssertTrue(preview.hasAdoptableChanges)
        XCTAssertFalse(preview.hasAdoptedChanges)
    }

    /// `isAIGenerated`・`sourceLabelKey`・`sourceURL`・`confidence`・`requiresConfirmation` を検証します。
    ///
    /// 責務: 生成モデル由来判定と全 6 種の出典ローカライズキーおよび参照 URL 保持を確認します。
    func testSourceMetadataAndAIGeneratedClassification() throws {
        let expectedURL = try XCTUnwrap(URL(string: "https://example.com/spec"))
        let cases: [(VehicleSpecificationSuggestion.SourceKind, Bool, String, Bool)] = [
            (.offlineCatalog, false, "garage.spec_lookup.source.offline_catalog", false),
            (.vinDecoded, false, "garage.spec_lookup.source.vin_decoded", false),
            (.documentOCRLLM, false, "garage.spec_lookup.source.document_ocr_llm", true),
            (.documentOCRRules, false, "garage.spec_lookup.source.document_ocr_rules", false),
            (.webTextLLM, false, "garage.spec_lookup.source.web_text_llm", true),
            (.webTextRules, true, "garage.spec_lookup.source.web_text_rules", true),
        ]
        let baseProfile = VehicleProfile(vin: "", name: "Test")

        for (sourceKind, explicitAI, expectedKey, expectedAI) in cases {
            let suggestion = VehicleSpecificationSuggestion(
                manufacturer: "Subaru",
                sourceKind: sourceKind,
                sourceURL: expectedURL,
                confidence: .medium,
                requiresConfirmation: true,
                isAIGenerated: explicitAI
            )
            let preview = VehicleSpecificationDiffPreview(currentProfile: baseProfile, suggestion: suggestion)
            XCTAssertEqual(preview.sourceKind, sourceKind)
            XCTAssertEqual(preview.sourceLabelKey, expectedKey)
            XCTAssertEqual(preview.sourceURL, expectedURL)
            XCTAssertEqual(preview.confidence, .medium)
            XCTAssertTrue(preview.requiresConfirmation)
            XCTAssertEqual(preview.isAIGenerated, expectedAI)
        }
    }

    /// 個別トグル・明示設定・全選択・全解除と変更不要項目の保護を検証します。
    ///
    /// 責務: `unchanged` 項目はトグルや全選択でも採用されず、差分項目だけ状態遷移することを確認します。
    func testToggleSettingAdoptionSelectAllAndDeselectAll() {
        let current = VehicleProfile(
            vin: "",
            name: "BRZ",
            manufacturer: "Subaru",
            modelYear: 2022
        )
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "GR86",
            modelCode: "ZD8",
            modelYear: 2024,
            sourceKind: .offlineCatalog,
            confidence: .high
        )

        let initial = VehicleSpecificationDiffPreview(currentProfile: current, suggestion: suggestion)
        XCTAssertEqual(initial.adoptedFields, [.modelCode])

        let toggledOverwrite = initial.toggling(field: .name)
        XCTAssertEqual(toggledOverwrite.adoptedFields, [.name, .modelCode])

        let toggledUnchanged = toggledOverwrite.toggling(field: .manufacturer)
        XCTAssertEqual(toggledUnchanged.adoptedFields, [.name, .modelCode])

        let toggledMissing = toggledUnchanged.toggling(field: .engineModel)
        XCTAssertEqual(toggledMissing.adoptedFields, [.name, .modelCode])

        let explicitSet = toggledMissing.settingAdoption(true, for: .modelYear)
            .settingAdoption(true, for: .manufacturer)
            .settingAdoption(false, for: .modelCode)
        XCTAssertEqual(explicitSet.adoptedFields, [.name, .modelYear])

        let allSelected = initial.selectingAll()
        XCTAssertEqual(allSelected.adoptedFields, [.name, .modelCode, .modelYear])

        let allDeselected = allSelected.deselectingAll()
        XCTAssertTrue(allDeselected.adoptedFields.isEmpty)
        XCTAssertFalse(allDeselected.hasAdoptedChanges)
    }

    /// 差分適用時に採用項目だけが反映され、未採用項目と識別・メタ属性が一切破壊されないことを検証します。
    ///
    /// 責務: `applyingAdoptedFields(to:)` が保護対象全プロパティをそのまま維持することを保証します。
    func testApplyingAdoptedFieldsPreservesUnadoptedFieldsAndProtectedMetadata() throws {
        let prefs = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .heavyDuty))
        let dueDate = Date(timeIntervalSince1970: 1_800_000_000)
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let deletedAt = Date(timeIntervalSince1970: 1_750_000_000)
        let photo = Data([0xFF, 0xD8, 0xFF])

        let original = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A0000000001",
            obdIdentifier: "OBD-KEEP",
            name: "Manual Name",
            manufacturer: "",
            engineModel: "",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50,
            modelYear: 2022,
            note: "Keep this user note",
            photoData: photo,
            isDefault: true,
            updatedAt: updatedAt,
            deletedAt: deletedAt,
            analysisPreferences: prefs,
            modelCode: "ZD8",
            inspectionDueDate: dueDate
        )
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "Suggested Name",
            modelCode: "ZN8",
            engineModel: "FA24",
            powertrain: .hybrid,
            energySources: [.electricity],
            tankCapacityLiters: 60,
            modelYear: 2025,
            sourceKind: .documentOCRLLM,
            confidence: .high,
            isAIGenerated: true
        )

        let preview = VehicleSpecificationDiffPreview(currentProfile: original, suggestion: suggestion)
        let applied = preview.applyingAdoptedFields(to: original)

        XCTAssertEqual(applied.manufacturer, "Subaru")
        XCTAssertEqual(applied.engineModel, "FA24")
        XCTAssertEqual(applied.name, "Manual Name")
        XCTAssertEqual(applied.modelCode, "ZD8")
        XCTAssertEqual(applied.powertrain, .combustion)
        XCTAssertEqual(applied.energySources, [.gasolinePremium])
        XCTAssertEqual(applied.tankCapacityLiters, 50)
        XCTAssertEqual(applied.modelYear, 2022)
        XCTAssertEqual(applied.id, original.id)
        XCTAssertEqual(applied.vin, original.vin)
        XCTAssertEqual(applied.obdIdentifier, original.obdIdentifier)
        XCTAssertEqual(applied.note, original.note)
        XCTAssertEqual(applied.photoData, photo)
        XCTAssertEqual(applied.isDefault, true)
        XCTAssertEqual(applied.updatedAt, updatedAt)
        XCTAssertEqual(applied.deletedAt, deletedAt)
        XCTAssertEqual(applied.analysisPreferences, prefs)
        XCTAssertEqual(applied.inspectionDueDate, dueDate)
    }

    /// `Field` 全ケースの識別子・ラベルキーと `FieldItem.id` の一貫性を検証します。
    ///
    /// 責務: 8 項目すべての順序・識別子・ローカライズキーの対応を固定します。
    func testFieldMetadataAndItemIdentity() {
        XCTAssertEqual(VehicleSpecificationDiffPreview.Field.allCases.map(\.id), [
            "manufacturer", "name", "modelCode", "engineModel",
            "powertrain", "energySources", "tankCapacityLiters", "modelYear"
        ])
        XCTAssertEqual(VehicleSpecificationDiffPreview.Field.allCases.map(\.labelKey), [
            "garage.field.manufacturer", "garage.field.name", "garage.field.model_code", "garage.field.engine_model",
            "garage.field.powertrain", "garage.field.energy", "garage.field.tank", "garage.field.model_year"
        ])
        let preview = VehicleSpecificationDiffPreview(
            currentProfile: VehicleProfile(vin: "", name: ""),
            suggestion: VehicleSpecificationSuggestion(manufacturer: "Mazda", sourceKind: .offlineCatalog, confidence: .low)
        )
        XCTAssertEqual(preview.items.first?.id, .manufacturer)
    }
}
