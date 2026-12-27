import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleEditorDraft` の初期化・ピッカー日時復元・往復保存変換を検証します。
@MainActor
final class VehicleEditorDraftTests: XCTestCase {
    /// 既存の型式コードと UTC 00:00 満了日が編集往復時にタイムゾーンズレなく保持されることを検証します。
    ///
    /// 責務: `America/Los_Angeles` 等の負オフセット環境でも日付の 1 日ズレやサイレント消失が起きないことを確認します。
    func testRoundTripPreservesModelCodeInspectionDateAndAllProfileFields() throws {
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let storedDueDate = try XCTUnwrap(utcCalendar.date(from: DateComponents(year: 2027, month: 5, day: 20)))

        var laCalendar = Calendar(identifier: .gregorian)
        laCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))

        let prefs = VehicleAnalysisPreferences(oilThermalProfile: .preset(for: .heavyDuty))
        let original = VehicleProfile(
            id: VehicleID(),
            vin: "JF1ZD8A0000000001",
            obdIdentifier: "OBD-1",
            name: "BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50,
            modelYear: 2024,
            note: "Track",
            photoData: Data([1, 2, 3]),
            isDefault: true,
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            deletedAt: nil,
            analysisPreferences: prefs,
            modelCode: "ZD8",
            inspectionDueDate: storedDueDate
        )

        var draft = VehicleEditorDraft(vehicle: original, calendar: laCalendar)
        XCTAssertEqual(draft.modelCodeInput, "ZD8")
        XCTAssertTrue(draft.hasInspectionDueDate)
        let components = laCalendar.dateComponents([.year, .month, .day], from: draft.inspectionPickerDate)
        XCTAssertEqual(components.year, 2027)
        XCTAssertEqual(components.month, 5)
        XCTAssertEqual(components.day, 20)

        draft.modelCodeInput = "  ZN8  "
        let rebuilt = draft.makeProfile(isVINEditable: false, calendar: laCalendar)
        XCTAssertEqual(rebuilt.id, original.id)
        XCTAssertEqual(rebuilt.vin, original.vin)
        XCTAssertEqual(rebuilt.obdIdentifier, original.obdIdentifier)
        XCTAssertEqual(rebuilt.modelCode, "ZN8")
        XCTAssertEqual(rebuilt.inspectionDueDate, storedDueDate)
        XCTAssertEqual(rebuilt.photoData, original.photoData)
        XCTAssertEqual(rebuilt.tankCapacityLiters, original.tankCapacityLiters)
        XCTAssertEqual(rebuilt.modelYear, original.modelYear)
        XCTAssertEqual(rebuilt.analysisPreferences, prefs)
    }

    /// 検査期限のトグル解除・空型式・手動 VIN 入力が保存プロフィールへ正しく反映されることを検証します。
    ///
    /// 責務: `hasInspectionDueDate == false` での期限クリア、空白型式の `nil` 正規化、手動 VIN 採用を確認します。
    func testClearInspectionBlankModelCodeAndManualVIN() throws {
        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let referenceDate = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: 23)))

        let original = VehicleProfile(
            vin: "",
            name: "Manual Car",
            modelCode: "ZC6",
            inspectionDueDate: Date(timeIntervalSince1970: 1_800_000_000)
        )

        var draft = VehicleEditorDraft(vehicle: original, calendar: tokyoCalendar, referenceDate: referenceDate)
        draft.vinInput = "JF1ZC6B0000000099"
        draft.modelCodeInput = "   "
        draft.hasInspectionDueDate = false

        let cleared = draft.makeProfile(isVINEditable: true, calendar: tokyoCalendar)
        XCTAssertEqual(cleared.vin, "JF1ZC6B0000000099")
        XCTAssertNil(cleared.modelCode)
        XCTAssertNil(cleared.inspectionDueDate)

        var emptyDraft = VehicleEditorDraft(
            vehicle: VehicleProfile(vin: "", name: "New"),
            calendar: tokyoCalendar,
            referenceDate: referenceDate
        )
        XCTAssertFalse(emptyDraft.hasInspectionDueDate)
        emptyDraft.hasInspectionDueDate = true
        let enabled = emptyDraft.makeProfile(isVINEditable: false, calendar: tokyoCalendar)
        XCTAssertEqual(
            enabled.inspectionDueDate,
            VehicleInspectionDeadlineStatus.normalizedStorageDate(from: referenceDate, in: tokyoCalendar)
        )
    }

    /// 諸元差分適用世代が進んだ場合のみ採用項目パッチが反映され、重複・空パッチでは手入力や写真が壊れないことを検証します。
    ///
    /// 責務: `applySpecificationPatchIfNeeded` の世代スキップ・空パッチ通過・採用項目のみ反映を保証します。
    func testApplySpecificationPatchIfNeededRespectsRevisionAndPreservesUserEdits() {
        let photo = Data([0xAA, 0xBB])
        let original = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "My BRZ",
            manufacturer: "",
            engineModel: "",
            note: "Keep memo",
            photoData: photo,
            modelCode: "OLD"
        )
        var draft = VehicleEditorDraft(vehicle: original)
        draft.vinInput = "CUSTOM-VIN"
        draft.modelCodeInput = "CUSTOM-CODE"

        let patch = VehicleSpecificationDraftPatch(
            adoptedFields: [.manufacturer, .engineModel],
            manufacturer: "Subaru",
            name: nil,
            modelCode: nil,
            engineModel: "FA24",
            powertrain: nil,
            energySources: nil,
            tankCapacityLiters: nil,
            modelYear: nil
        )
        var lastAppliedRevision = 1

        XCTAssertFalse(
            draft.applySpecificationPatchIfNeeded(patch, latestRevision: 1, lastAppliedRevision: &lastAppliedRevision)
        )
        XCTAssertEqual(lastAppliedRevision, 1)
        XCTAssertEqual(draft.profile.manufacturer, "")

        XCTAssertFalse(
            draft.applySpecificationPatchIfNeeded(nil, latestRevision: 2, lastAppliedRevision: &lastAppliedRevision)
        )
        XCTAssertEqual(lastAppliedRevision, 2)
        XCTAssertEqual(draft.profile.manufacturer, "")

        let emptyPatch = VehicleSpecificationDraftPatch(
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
        XCTAssertFalse(
            draft.applySpecificationPatchIfNeeded(emptyPatch, latestRevision: 3, lastAppliedRevision: &lastAppliedRevision)
        )
        XCTAssertEqual(lastAppliedRevision, 3)

        XCTAssertTrue(
            draft.applySpecificationPatchIfNeeded(patch, latestRevision: 4, lastAppliedRevision: &lastAppliedRevision)
        )
        XCTAssertEqual(lastAppliedRevision, 4)
        XCTAssertEqual(draft.profile.manufacturer, "Subaru")
        XCTAssertEqual(draft.profile.engineModel, "FA24")
        XCTAssertEqual(draft.profile.name, "My BRZ")
        XCTAssertEqual(draft.profile.note, "Keep memo")
        XCTAssertEqual(draft.profile.photoData, photo)
        XCTAssertEqual(draft.vinInput, "CUSTOM-VIN")
        XCTAssertEqual(draft.modelCodeInput, "CUSTOM-CODE")
    }

    /// 編集開始直後や空エネルギー源の自動補完だけでは `hasUnsavedChanges` が `false` であることを検証します。
    ///
    /// 責務: `.onAppear` の既定エネルギー源補完や正規化後の空白トリミングにより未編集時の誤検知が起きないことを確認します。
    func testHasUnsavedChangesIsFalseInitiallyAndAfterNormalizationEquivalents() throws {
        var laCalendar = Calendar(identifier: .gregorian)
        laCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let storedDueDate = try XCTUnwrap(utcCalendar.date(from: DateComponents(year: 2027, month: 8, day: 15)))
        let referenceDate = try XCTUnwrap(laCalendar.date(from: DateComponents(year: 2026, month: 6, day: 10)))

        var emptySourcesDraft = VehicleEditorDraft(
            vehicle: VehicleProfile(
                vin: "JF1ZD8A0000000010",
                name: "BRZ",
                powertrain: .hybrid,
                energySources: [],
                modelCode: "ZD8",
                inspectionDueDate: storedDueDate
            ),
            calendar: laCalendar,
            referenceDate: referenceDate
        )
        XCTAssertFalse(emptySourcesDraft.hasUnsavedChanges(isVINEditable: true, calendar: laCalendar))
        XCTAssertFalse(emptySourcesDraft.hasUnsavedChanges(isVINEditable: false, calendar: laCalendar))

        emptySourcesDraft.profile.energySources = VehicleEnergySourcePolicy.sourcesForEditing(
            emptySourcesDraft.profile.energySources,
            powertrain: emptySourcesDraft.profile.powertrain
        )
        XCTAssertFalse(emptySourcesDraft.hasUnsavedChanges(isVINEditable: false, calendar: laCalendar))

        emptySourcesDraft.modelCodeInput = "  ZD8 \n"
        XCTAssertFalse(emptySourcesDraft.hasUnsavedChanges(isVINEditable: false, calendar: laCalendar))

        var noDueDateDraft = VehicleEditorDraft(
            vehicle: VehicleProfile(vin: "", name: "Blank", modelCode: nil, inspectionDueDate: nil),
            calendar: laCalendar,
            referenceDate: referenceDate
        )
        XCTAssertFalse(noDueDateDraft.hasUnsavedChanges(isVINEditable: true, calendar: laCalendar))
        noDueDateDraft.modelCodeInput = "   "
        noDueDateDraft.inspectionPickerDate = referenceDate.addingTimeInterval(86_400 * 5)
        XCTAssertFalse(noDueDateDraft.hasUnsavedChanges(isVINEditable: true, calendar: laCalendar))
        XCTAssertFalse(noDueDateDraft.hasUnsavedChanges(isVINEditable: false))
    }

    /// 車両プロフィール各属性の変更が `hasUnsavedChanges` で検知され、元の値へ戻すと `false` に戻ることを検証します。
    ///
    /// 責務: 基本情報・動力・諸元・実験設定の変更検知と手動復元時の一致判定を確認します。
    func testHasUnsavedChangesDetectsAndRevertsProfileFieldMutations() {
        let base = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "BRZ",
            manufacturer: "SUBARU",
            engineModel: "FA24",
            powertrain: .combustion,
            energySources: [.gasolinePremium],
            tankCapacityLiters: 50,
            modelYear: 2024,
            note: "Track",
            modelCode: "ZD8",
            collectsExperimentalPIDs: false
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.name = "GR86" }, revert: { $0.profile.name = "BRZ" }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.manufacturer = "TOYOTA" }, revert: { $0.profile.manufacturer = "SUBARU" }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.engineModel = "FA20" }, revert: { $0.profile.engineModel = "FA24" }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.powertrain = .hybrid }, revert: { $0.profile.powertrain = .combustion }
        )
        assertSingleChangeDetectedAndReverted(
            base: base,
            mutate: { $0.profile.energySources = [.gasolineRegular] },
            revert: { $0.profile.energySources = [.gasolinePremium] }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.tankCapacityLiters = 55 }, revert: { $0.profile.tankCapacityLiters = 50 }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.modelYear = 2025 }, revert: { $0.profile.modelYear = 2024 }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.profile.note = "Street" }, revert: { $0.profile.note = "Track" }
        )
        assertSingleChangeDetectedAndReverted(
            base: base,
            mutate: { $0.profile.collectsExperimentalPIDs = true },
            revert: { $0.profile.collectsExperimentalPIDs = false }
        )
        assertSingleChangeDetectedAndReverted(
            base: base, mutate: { $0.modelCodeInput = "ZN8" }, revert: { $0.modelCodeInput = "  ZD8  " }
        )
    }

    /// VIN 編集可否・検査期限・写真変更・諸元補完パッチが `hasUnsavedChanges` に正しく反映されることを検証します。
    ///
    /// 責務: 手動入力時のみの VIN 差分検知・復元、写真追加/差し替え/削除と復元、検査期限変更、諸元パッチ反映を保証します。
    func testHasUnsavedChangesDetectsVINInspectionPhotoAndSpecificationPatch() throws {
        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let dueDate = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2027, month: 4, day: 1)))

        let base = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "BRZ",
            manufacturer: "",
            engineModel: "",
            photoData: Data([0x01, 0x02]),
            inspectionDueDate: dueDate
        )

        var vinDraft = VehicleEditorDraft(vehicle: base, calendar: tokyoCalendar)
        vinDraft.vinInput = "JF1ZD8A0000009999"
        XCTAssertFalse(vinDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))
        XCTAssertTrue(vinDraft.hasUnsavedChanges(isVINEditable: true, calendar: tokyoCalendar))
        vinDraft.vinInput = "JF1ZD8A0000000001"
        XCTAssertFalse(vinDraft.hasUnsavedChanges(isVINEditable: true, calendar: tokyoCalendar))

        assertSingleChangeDetectedAndReverted(
            base: base,
            calendar: tokyoCalendar,
            mutate: { $0.hasInspectionDueDate = false },
            revert: { $0.hasInspectionDueDate = true }
        )
        assertSingleChangeDetectedAndReverted(
            base: base,
            calendar: tokyoCalendar,
            mutate: { $0.inspectionPickerDate = $0.inspectionPickerDate.addingTimeInterval(86_400) },
            revert: { $0.inspectionPickerDate = $0.inspectionPickerDate.addingTimeInterval(-86_400) }
        )
        assertSingleChangeDetectedAndReverted(
            base: base,
            calendar: tokyoCalendar,
            mutate: { $0.profile.photoData = Data([0x03, 0x04]) },
            revert: { $0.profile.photoData = Data([0x01, 0x02]) }
        )
        assertSingleChangeDetectedAndReverted(
            base: base,
            calendar: tokyoCalendar,
            mutate: { $0.profile.photoData = nil },
            revert: { $0.profile.photoData = Data([0x01, 0x02]) }
        )

        let noPhotoBase = VehicleProfile(vin: "V1", name: "NoPhoto", photoData: nil)
        assertSingleChangeDetectedAndReverted(
            base: noPhotoBase,
            calendar: tokyoCalendar,
            mutate: { $0.profile.photoData = Data([0xAA]) },
            revert: { $0.profile.photoData = nil }
        )

        var patchDraft = VehicleEditorDraft(vehicle: base, calendar: tokyoCalendar)
        var lastRevision = 0
        let emptyPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [], manufacturer: nil, name: nil, modelCode: nil, engineModel: nil,
            powertrain: nil, energySources: nil, tankCapacityLiters: nil, modelYear: nil
        )
        XCTAssertFalse(patchDraft.applySpecificationPatchIfNeeded(emptyPatch, latestRevision: 1, lastAppliedRevision: &lastRevision))
        XCTAssertFalse(patchDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))

        let appliedPatch = VehicleSpecificationDraftPatch(
            adoptedFields: [.manufacturer], manufacturer: "SUBARU", name: nil, modelCode: nil, engineModel: nil,
            powertrain: nil, energySources: nil, tankCapacityLiters: nil, modelYear: nil
        )
        XCTAssertTrue(patchDraft.applySpecificationPatchIfNeeded(appliedPatch, latestRevision: 2, lastAppliedRevision: &lastRevision))
        XCTAssertTrue(patchDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))
    }

    /// `nil` 境界遷移・手動 VIN 復元・同日内時刻差・観測 VIN 登録初期状態での未保存判定を検証します。
    ///
    /// 責務: `tankCapacityLiters`/`modelYear` の `nil` 往復、空文字 VIN 編集復元、検査期限同日時刻差の無視、
    /// 観測 VIN 登録時の自動補完・入力・削除フローを一貫検証します。
    func testHasUnsavedChangesCoversNilTransitionsSameDayTimeAndObservedVINFlow() throws {
        var tokyoCalendar = Calendar(identifier: .gregorian)
        tokyoCalendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let dueDate = try XCTUnwrap(tokyoCalendar.date(from: DateComponents(year: 2027, month: 4, day: 1)))

        let nilFieldsBase = VehicleProfile(
            vin: "", name: "", tankCapacityLiters: nil, modelYear: nil, inspectionDueDate: dueDate
        )
        assertSingleChangeDetectedAndReverted(
            base: nilFieldsBase,
            calendar: tokyoCalendar,
            mutate: { $0.profile.tankCapacityLiters = 50 },
            revert: { $0.profile.tankCapacityLiters = nil }
        )
        assertSingleChangeDetectedAndReverted(
            base: nilFieldsBase,
            calendar: tokyoCalendar,
            mutate: { $0.profile.modelYear = 2024 },
            revert: { $0.profile.modelYear = nil }
        )
        assertSingleChangeDetectedAndReverted(
            base: nilFieldsBase,
            calendar: tokyoCalendar,
            isVINEditable: true,
            mutate: { $0.vinInput = "JF1ZD8A0000001234" },
            revert: { $0.vinInput = "" }
        )

        var sameDayDraft = VehicleEditorDraft(vehicle: nilFieldsBase, calendar: tokyoCalendar)
        sameDayDraft.vinInput = "  "
        XCTAssertTrue(sameDayDraft.hasUnsavedChanges(isVINEditable: true, calendar: tokyoCalendar))
        sameDayDraft.vinInput = ""
        sameDayDraft.inspectionPickerDate = sameDayDraft.inspectionPickerDate.addingTimeInterval(15 * 3_600 + 30 * 60)
        XCTAssertFalse(sameDayDraft.hasUnsavedChanges(isVINEditable: true, calendar: tokyoCalendar))

        var observedDraft = VehicleEditorDraft(
            vehicle: VehicleProfile(
                vin: "JF1ZD8A0000000077", name: "", powertrain: .combustion, energySources: [], inspectionDueDate: nil
            ),
            calendar: tokyoCalendar
        )
        observedDraft.profile.energySources = VehicleEnergySourcePolicy.sourcesForEditing(
            observedDraft.profile.energySources,
            powertrain: observedDraft.profile.powertrain
        )
        observedDraft.vinInput = "IGNORED-BY-LOCKED-VIN"
        XCTAssertFalse(observedDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))

        observedDraft.profile.name = "My ZD8"
        XCTAssertTrue(observedDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))
        observedDraft.profile.name = ""
        XCTAssertFalse(observedDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))

        observedDraft.profile.photoData = Data([0x10, 0x20])
        XCTAssertTrue(observedDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))
        observedDraft.profile.photoData = nil
        XCTAssertFalse(observedDraft.hasUnsavedChanges(isVINEditable: false, calendar: tokyoCalendar))
    }

    /// 1 箇所だけ変更したドラフトで `hasUnsavedChanges == true` となり、手動復元で `false` へ戻ることを検証する補助です。
    ///
    /// 責務: 初期再代入ではなく対象フィールド値の実復元（`revert` クロージャ）によって一致復帰を検証します。
    private func assertSingleChangeDetectedAndReverted(
        base: VehicleProfile,
        calendar: Calendar = .autoupdatingCurrent,
        isVINEditable: Bool = false,
        file: StaticString = #filePath,
        line: UInt = #line,
        mutate: (inout VehicleEditorDraft) -> Void,
        revert: (inout VehicleEditorDraft) -> Void
    ) {
        var draft = VehicleEditorDraft(vehicle: base, calendar: calendar)
        XCTAssertFalse(draft.hasUnsavedChanges(isVINEditable: isVINEditable, calendar: calendar), file: file, line: line)
        mutate(&draft)
        XCTAssertTrue(draft.hasUnsavedChanges(isVINEditable: isVINEditable, calendar: calendar), file: file, line: line)
        revert(&draft)
        XCTAssertFalse(draft.hasUnsavedChanges(isVINEditable: isVINEditable, calendar: calendar), file: file, line: line)
    }
}
