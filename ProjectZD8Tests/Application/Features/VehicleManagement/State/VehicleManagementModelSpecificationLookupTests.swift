import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel+SpecificationLookup` の検索・OCR・差分操作・エラー保持を検証します。
@MainActor
final class VehicleManagementModelSpecificationLookupTests: XCTestCase {
    private enum LookupError: Error {
        case catalogFailed
        case extractionFailed
    }

    /// 編集中でない場合はシート表示や候補選択を無視し、編集中なら基準プロフィールを更新することを検証します。
    ///
    /// 責務: `editingVehicle == nil` ガードと `targetDraftProfile` 捕捉の正確性を確認します。
    func testSheetPresentAndSuggestionSelectGuardAgainstNoEditingVehicle() async {
        let model = VehicleSpecificationLookupTestSupport.makeModel()
        let suggestion = VehicleSpecificationSuggestion(manufacturer: "Subaru", sourceKind: .offlineCatalog, confidence: .high)

        model.send(.specificationLookupSheetPresented(currentProfile: nil))
        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)

        model.send(.specificationSuggestionSelected(suggestion, currentProfile: nil))
        XCTAssertNil(model.state.specificationLookup.diffPreview)

        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: nil))
        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)

        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: nil))
        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)

        model.send(.specificationDiffApplied)
        XCTAssertEqual(model.state.specificationLookup.specificationRevision, 0)

        let baseline = VehicleProfile(vin: "JF1ZD8A0000000001", name: "Draft BRZ", manufacturer: "Subaru")
        model.send(.manualRegistrationRequested)
        model.state.specificationLookup.failureKey = "stale.error"
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertEqual(model.state.specificationLookup.targetDraftProfile, baseline)
        XCTAssertNil(model.state.specificationLookup.failureKey)
    }

    /// オフライン辞書検索で候補 0 件・1 件・複数件および失敗時に正しく遷移し、ドラフトを保持することを検証します。
    ///
    /// 責務: 候補数別分岐・`specificationSuggestionSelected`・エラー時の `editingVehicle` 非破壊を保証します。
    func testCatalogSearchHandlesZeroOneMultipleAndFailurePreservingDraft() async {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(lookupPort: lookupPort)
        let photo = Data([0xAA, 0xBB])
        let draftProfile = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            name: "Manual Name",
            note: "Keep Note",
            photoData: photo,
            modelCode: "ZD8"
        )
        model.send(.manualRegistrationRequested)
        model.state.editingVehicle = draftProfile

        lookupPort.nextResult = .success([])
        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: draftProfile))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.hasSearchedCatalog }
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertNil(model.state.specificationLookup.diffPreview)
        XCTAssertNil(model.state.specificationLookup.failureKey)

        let single = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "ZD8",
            engineModel: "FA24",
            sourceKind: .offlineCatalog,
            confidence: .high
        )
        lookupPort.nextResult = .success([single])
        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: draftProfile))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.diffPreview != nil }
        XCTAssertEqual(model.state.specificationLookup.suggestions, [single])
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.adoptedFields, [.manufacturer, .engineModel])

        let second = VehicleSpecificationSuggestion(
            manufacturer: "Toyota",
            name: "GR86",
            modelCode: "ZN8",
            engineModel: "FA24",
            sourceKind: .offlineCatalog,
            confidence: .medium
        )
        lookupPort.nextResult = .success([single, second])
        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: draftProfile))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.phase == .idle && model.state.specificationLookup.suggestions.count == 2
        }
        XCTAssertNil(model.state.specificationLookup.diffPreview)

        model.send(.specificationSuggestionSelected(second, currentProfile: draftProfile))
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.suggestion, second)

        lookupPort.nextResult = .failure(LookupError.catalogFailed)
        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: draftProfile))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.failureKey != nil }
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertEqual(model.state.specificationLookup.failureKey, "garage.spec_lookup.error.catalog")
        XCTAssertEqual(model.state.editingVehicle?.photoData, photo)
        XCTAssertEqual(model.state.editingVehicle?.name, "Manual Name")

        model.send(.specificationLookupErrorCleared)
        XCTAssertNil(model.state.specificationLookup.failureKey)
    }

    /// 辞書検索クエリが常に `allowVINTransmission == false`・空白正規化・動的ロケール注入となることを検証します。
    ///
    /// 責務: 明示クエリに `allowVINTransmission: true` を渡しても `false` へ強制されることを確認します。
    func testCatalogSearchForcesNoVINTransmissionTrimsFieldsAndUsesLocaleProvider() async {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        let localeBox = LockedLocaleBox(Locale(identifier: "ja_JP"))
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            lookupPort: lookupPort,
            localeProvider: { localeBox.current }
        )
        let baseline = VehicleProfile(
            vin: "  JF1ZD8A0000000001  ",
            name: "   ",
            manufacturer: "  Subaru  ",
            modelYear: 2024,
            modelCode: "  3BA-ZD8  "
        )
        model.send(.manualRegistrationRequested)

        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.recordedQueries.count == 1 }
        let firstQuery = lookupPort.recordedQueries[0]
        XCTAssertEqual(firstQuery.vin, "JF1ZD8A0000000001")
        XCTAssertNil(firstQuery.name)
        XCTAssertEqual(firstQuery.manufacturer, "Subaru")
        XCTAssertEqual(firstQuery.modelCode, "3BA-ZD8")
        XCTAssertEqual(firstQuery.modelYear, 2024)
        XCTAssertEqual(firstQuery.locale, Locale(identifier: "ja_JP"))
        XCTAssertFalse(firstQuery.allowVINTransmission)

        localeBox.current = Locale(identifier: "en_US")
        let explicit = VehicleSpecificationQuery(
            vin: "  VIN123  ",
            modelCode: "  ",
            manufacturer: " Toyota ",
            name: " GR86 ",
            modelYear: 2025,
            locale: Locale(identifier: "fr_FR"),
            allowVINTransmission: true
        )
        model.send(.specificationCatalogSearchRequested(query: explicit, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.recordedQueries.count == 2 }
        let secondQuery = lookupPort.recordedQueries[1]
        XCTAssertEqual(secondQuery.vin, "VIN123")
        XCTAssertNil(secondQuery.modelCode)
        XCTAssertEqual(secondQuery.manufacturer, "Toyota")
        XCTAssertEqual(secondQuery.name, "GR86")
        XCTAssertEqual(secondQuery.locale, Locale(identifier: "en_US"))
        XCTAssertFalse(secondQuery.allowVINTransmission)
    }

    /// 書類 OCR（URL / Data）→ 構造化抽出が正常完了し、`sourceKind: .documentOCR` と現在ロケールを渡すことを検証します。
    ///
    /// 責務: `.runningOCR` → `.extractingSpecification` → `.idle` 遷移と `diffPreview` 生成を確認します。
    func testDocumentOCRToExtractionSuccessUpdatesPreviewAndPropagatesLocale() async {
        let ocrPort = ControllableVehicleDocumentOCRPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        ocrPort.holds = true
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            ocrPort: ocrPort,
            extractionPort: extractionPort,
            localeProvider: { Locale(identifier: "es_ES") }
        )
        let draft = VehicleProfile(vin: "", name: "")
        let extracted = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            sourceKind: .documentOCRLLM,
            confidence: .medium,
            isAIGenerated: true
        )
        extractionPort.nextResult = .success(extracted)
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: draft))

        let pdfURL = URL(fileURLWithPath: "/tmp/shaken.pdf")
        model.send(.specificationDocumentOCRRequested(source: .fileURL(pdfURL, kind: .pdf), currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.pendingCount == 1 }
        XCTAssertEqual(model.state.specificationLookup.phase, .runningOCR)

        ocrPort.resumeOldest(with: .success("SUBARU BRZ 3BA-ZD8 FA24"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.phase == .idle }

        XCTAssertEqual(extractionPort.recordedCalls.count, 1)
        XCTAssertEqual(extractionPort.recordedCalls[0].sourceKind, .documentOCR)
        XCTAssertNil(extractionPort.recordedCalls[0].sourceURL)
        XCTAssertEqual(extractionPort.recordedCalls[0].localeIdentifier, "es_ES")
        XCTAssertEqual(model.state.specificationLookup.suggestions, [extracted])
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.isAIGenerated, true)
    }

    /// OCR 全失敗種別・抽出 0 件・抽出例外が生テキストを漏らさず静的エラーキーへ変換し、ドラフトと写真を保持することを検証します。
    ///
    /// 責務: `VehicleDocumentOCRError` 全 5 ケースと `nil` 抽出・一般例外を網羅します。
    func testDocumentOCRFailuresAndEmptyExtractionUseStaticKeysAndPreserveDraft() async {
        let ocrPort = ControllableVehicleDocumentOCRPort()
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(ocrPort: ocrPort, extractionPort: extractionPort)
        let photo = Data([0xCA, 0xFE])
        let draft = VehicleProfile(vin: "VIN-KEEP", name: "KeepCar", note: "KeepMemo", photoData: photo)
        model.send(.manualRegistrationRequested)
        model.state.editingVehicle = draft
        model.send(.specificationLookupSheetPresented(currentProfile: draft))

        let ocrExpectations: [(VehicleDocumentOCRError, String)] = [
            (.emptyInput, "garage.spec_lookup.error.ocr_empty"),
            (.emptyRecognizedText, "garage.spec_lookup.error.ocr_empty"),
            (.fileTooLarge, "garage.spec_lookup.error.ocr_file_too_large"),
            (.unreadableDocument, "garage.spec_lookup.error.ocr_unreadable"),
            (.recognitionFailed, "garage.spec_lookup.error.ocr_failed"),
        ]
        for (error, expectedKey) in ocrExpectations {
            ocrPort.nextResult = .failure(error)
            model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: draft))
            _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.specificationLookup.failureKey == expectedKey }
            XCTAssertEqual(model.state.specificationLookup.phase, .idle)
            XCTAssertEqual(model.state.editingVehicle, draft)
        }

        ocrPort.nextResult = .success("OCR TEXT SHOULD NOT LEAK")
        extractionPort.nextResult = .success(nil)
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .pdf), currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.no_fields"
        }
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertEqual(model.state.editingVehicle, draft)

        extractionPort.nextResult = .failure(LookupError.extractionFailed)
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .pdf), currentProfile: draft))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
            model.state.specificationLookup.failureKey == "garage.spec_lookup.error.extraction_failed"
        }
        XCTAssertEqual(model.state.editingVehicle, draft)
    }

    /// 差分トグル・全選択/解除・戻る・適用が採用項目のみ反映し、世代更新とシート閉鎖を行うことを検証します。
    ///
    /// 責務: `specificationRevision` インクリメント・`lastAppliedSpecificationPatch` 保存・未採用項目保護を確認します。
    func testDiffToggleSelectAllReturnAndApplyUpdatesDraftNonDestructively() {
        let model = VehicleSpecificationLookupTestSupport.makeModel()
        let photo = Data([0x12, 0x34])
        let base = VehicleProfile(
            vin: "JF1ZD8A0000000001",
            obdIdentifier: "OBD-1",
            name: "User BRZ",
            manufacturer: "",
            engineModel: "",
            note: "Track setup",
            photoData: photo
        )
        model.send(.manualRegistrationRequested)
        model.state.editingVehicle = base

        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            name: "Suggested BRZ",
            modelCode: "3BA-ZD8",
            engineModel: "FA24",
            sourceKind: .offlineCatalog,
            confidence: .high
        )
        model.send(.specificationLookupSheetPresented(currentProfile: base))
        model.send(.specificationSuggestionSelected(suggestion, currentProfile: base))
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.adoptedFields, [.manufacturer, .modelCode, .engineModel])

        model.send(.specificationDiffFieldToggled(.engineModel))
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.adoptedFields, [.manufacturer, .modelCode])

        model.send(.specificationDiffAllSelectionChanged(isSelected: false))
        XCTAssertEqual(model.state.specificationLookup.diffPreview?.adoptedFields, [])

        model.send(.specificationDiffAllSelectionChanged(isSelected: true))
        XCTAssertEqual(
            model.state.specificationLookup.diffPreview?.adoptedFields,
            [.manufacturer, .name, .modelCode, .engineModel]
        )

        model.send(.specificationDiffReturned)
        XCTAssertNil(model.state.specificationLookup.diffPreview)

        model.send(.specificationSuggestionSelected(suggestion, currentProfile: base))
        model.send(.specificationDiffFieldToggled(.modelCode))
        model.send(.specificationDiffApplied)

        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)
        XCTAssertNil(model.state.specificationLookup.diffPreview)
        XCTAssertEqual(model.state.specificationLookup.specificationRevision, 1)
        XCTAssertEqual(model.state.specificationLookup.lastAppliedSpecificationPatch?.adoptedFields, [.manufacturer, .engineModel])
        XCTAssertEqual(model.state.editingVehicle?.manufacturer, "Subaru")
        XCTAssertEqual(model.state.editingVehicle?.engineModel, "FA24")
        XCTAssertEqual(model.state.editingVehicle?.name, "User BRZ")
        XCTAssertNil(model.state.editingVehicle?.modelCode)
        XCTAssertEqual(model.state.editingVehicle?.photoData, photo)
        XCTAssertEqual(model.state.editingVehicle?.note, "Track setup")
        XCTAssertEqual(model.state.editingVehicle?.vin, "JF1ZD8A0000000001")
    }

    /// 処理中キャンセルがシートを閉じずに入力コンテキストを保ち、シート閉鎖のみが全一時状態を破棄することを検証します。
    ///
    /// 責務: `.specificationLookupCancelled`（M-1）と `.specificationLookupSheetDismissed` の責務分離を確認します。
    func testCancelKeepsSheetPresentedWhileDismissResetsTransientState() async {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        lookupPort.holds = true
        let ocrPort = ControllableVehicleDocumentOCRPort()
        ocrPort.holds = true
        let model = VehicleSpecificationLookupTestSupport.makeModel(lookupPort: lookupPort, ocrPort: ocrPort)
        let baseline = VehicleProfile(vin: "JF1ZD8A0000000001", name: "Draft BRZ", manufacturer: "Subaru")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))

        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        XCTAssertEqual(model.state.specificationLookup.phase, .searchingCatalog)

        model.send(.specificationLookupCancelled)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.cancellationCount == 1 }
        lookupPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()

        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertNil(model.state.specificationLookup.failureKey)
        XCTAssertEqual(model.state.specificationLookup.targetDraftProfile, baseline)

        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: baseline))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.pendingCount == 1 }
        XCTAssertEqual(model.state.specificationLookup.phase, .runningOCR)

        model.send(.specificationLookupCancelled)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.cancellationCount == 1 }
        ocrPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()

        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertEqual(model.state.specificationLookup.targetDraftProfile, baseline)

        model.send(.specificationLookupSheetDismissed)
        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)
        XCTAssertNil(model.state.specificationLookup.targetDraftProfile)
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertNil(model.state.specificationLookup.diffPreview)
    }

    /// シート閉鎖後に遅着した書類 OCR 開始要求を無視し、閉じたシートが再表示されないことを検証します。
    ///
    /// 責務: `PhotosPicker` やドロップ読込完了の遅着に対する `isSheetPresented` ガード（M-2）を確認します。
    func testDocumentOCRRequestedIsIgnoredWhenSheetIsDismissed() async {
        let ocrPort = ControllableVehicleDocumentOCRPort()
        let model = VehicleSpecificationLookupTestSupport.makeModel(ocrPort: ocrPort)
        let baseline = VehicleProfile(vin: "JF1ZD8A0000000001", name: "Draft BRZ")
        model.send(.manualRegistrationRequested)
        model.send(.specificationLookupSheetPresented(currentProfile: baseline))
        model.send(.specificationLookupSheetDismissed)

        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)

        model.send(.specificationDocumentOCRRequested(source: .data(Data([1, 2, 3]), kind: .image), currentProfile: baseline))
        await VehicleSpecificationLookupTestSupport.settle()

        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)
        XCTAssertEqual(model.state.specificationLookup.phase, .idle)
        XCTAssertTrue(ocrPort.recordedSources.isEmpty)
    }
}
