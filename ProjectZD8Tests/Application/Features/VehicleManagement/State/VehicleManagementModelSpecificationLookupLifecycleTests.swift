import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleManagementModel` 諸元補完の世代破棄・全キャンセル経路・OS ライフサイクル再同期保護を検証します。
@MainActor
final class VehicleManagementModelSpecificationLookupLifecycleTests: XCTestCase {
    private enum LifecycleError: Error {
        case failed
    }

    /// 検索・OCR 実行中に `editingSessionID` が変化した際、旧セッションの成功・失敗結果が破棄されることを検証します。
    ///
    /// 責務: 編集キャンセル後の別車両編集開始で、遅着の候補やエラーが新編集セッションを汚染しないことを確認します。
    func testStaleOutcomesDiscardedWhenEditingSessionIDChanges() async {
        let repo = ControllableVehicleRepository()
        let carA = VehicleProfile(vin: "VIN-A", name: "Car A")
        let carB = VehicleProfile(vin: "VIN-B", name: "Car B")
        repo.vehiclesByAccount["acc-1"] = [carA, carB]

        let lookupPort = ControllableVehicleSpecificationLookupPort()
        lookupPort.holds = true
        let ocrPort = ControllableVehicleDocumentOCRPort()
        ocrPort.holds = true

        let model = VehicleSpecificationLookupTestSupport.makeModel(
            repository: repo,
            lookupPort: lookupPort,
            ocrPort: ocrPort
        )
        model.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles }

        model.send(.editRequested(carA.id))
        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }

        model.send(.editCancelled)
        model.send(.editRequested(carB.id))

        let staleSuggestion = VehicleSpecificationSuggestion(manufacturer: "StaleMake", sourceKind: .offlineCatalog, confidence: .high)
        lookupPort.resumeOldest(with: .success([staleSuggestion]))
        await VehicleSpecificationLookupTestSupport.settle()

        XCTAssertEqual(model.state.editingVehicle?.id, carB.id)
        XCTAssertFalse(model.state.specificationLookup.isSheetPresented)
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertNil(model.state.specificationLookup.diffPreview)

        model.send(.specificationLookupSheetPresented(currentProfile: carB))
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: carB))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.pendingCount == 1 }
        model.send(.editCancelled)
        model.send(.editRequested(carA.id))

        ocrPort.resumeOldest(with: .failure(VehicleDocumentOCRError.recognitionFailed))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertNil(model.state.specificationLookup.failureKey)
        XCTAssertEqual(model.state.editingVehicle?.id, carA.id)

        model.send(.specificationCatalogSearchRequested(query: nil, currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
        model.send(.editCancelled)
        model.send(.editRequested(carB.id))
        lookupPort.resumeOldest(with: .failure(LifecycleError.failed))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertNil(model.state.specificationLookup.failureKey)
        XCTAssertEqual(model.state.editingVehicle?.id, carB.id)
    }

    /// アカウント切替中に OCR / 構造化抽出が遅着しても新アカウント状態が汚染されないことを検証します。
    ///
    /// 責務: `accountGeneration` 変化後に OCR 完了および抽出結果が破棄されることを保証します。
    func testAccountSwitchDiscardsStaleOCRAndExtractionOutcomes() async {
        let repo = ControllableVehicleRepository()
        let carA = VehicleProfile(vin: "VIN-A", name: "Car A")
        repo.vehiclesByAccount["acc-1"] = [carA]
        repo.vehiclesByAccount["acc-2"] = []

        let ocrPort = ControllableVehicleDocumentOCRPort()
        ocrPort.holds = true
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        extractionPort.holds = true
        let model = VehicleSpecificationLookupTestSupport.makeModel(
            repository: repo,
            ocrPort: ocrPort,
            extractionPort: extractionPort
        )
        model.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles }
        model.send(.editRequested(carA.id))
        model.send(.specificationLookupSheetPresented(currentProfile: carA))

        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .pdf), currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.pendingCount == 1 }
        model.send(.accountIdentifierChanged("acc-2"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }

        ocrPort.resumeOldest(with: .success("SUBARU BRZ"))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertEqual(extractionPort.recordedCalls.count, 0)
        XCTAssertEqual(model.state, VehicleManagementState(phase: .idle, hasLoadedVehicles: true))

        model.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles }
        model.send(.editRequested(carA.id))
        model.send(.specificationLookupSheetPresented(currentProfile: carA))
        ocrPort.holds = false
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .pdf), currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }

        model.send(.accountIdentifierChanged("acc-2"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }

        extractionPort.resumeOldest(with: .failure(LifecycleError.failed))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertNil(model.state.specificationLookup.failureKey)
        XCTAssertNil(model.state.editingVehicle)

        model.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles }
        model.send(.editRequested(carA.id))
        model.send(.specificationLookupSheetPresented(currentProfile: carA))
        model.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .pdf), currentProfile: carA))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }
        model.send(.accountIdentifierChanged("acc-2"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles && model.state.phase == .idle }

        let staleExtracted = VehicleSpecificationSuggestion(manufacturer: "StaleOCR", sourceKind: .documentOCRLLM, confidence: .high)
        extractionPort.resumeOldest(with: .success(staleExtracted))
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertTrue(model.state.specificationLookup.suggestions.isEmpty)
        XCTAssertNil(model.state.specificationLookup.diffPreview)
    }

    /// 補完キャンセル・シート閉じ・編集終了・登録終了・識別開始・保存・`deinit` でタスクがキャンセルされることを検証します。
    ///
    /// 責務: すべての停止・画面離脱・保存・解放経路で進行中の検索および OCR タスクが確実に停止することを確認します。
    func testAllCancellationPathsCancelInFlightTasksAndDeinitCleansUp() async {
        let repo = ControllableVehicleRepository()
        let car1 = VehicleProfile(vin: "VIN-1", name: "Car 1")
        repo.vehiclesByAccount["acc-1"] = [car1]

        let lookupPort = ControllableVehicleSpecificationLookupPort()
        lookupPort.holds = true
        let ocrPort = ControllableVehicleDocumentOCRPort()
        ocrPort.holds = true

        var model: VehicleManagementModel? = VehicleSpecificationLookupTestSupport.makeModel(
            repository: repo,
            lookupPort: lookupPort,
            ocrPort: ocrPort
        )
        model?.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model?.state.hasLoadedVehicles == true }

        let cancelActions: [VehicleManagementAction] = [
            .specificationLookupCancelled,
            .specificationLookupSheetDismissed,
            .editCancelled,
            .identifyRequested(OBDConnectionEndpoint(adapter: DemoOBDAdapter.candidate)),
            .vehicleSaved(car1),
        ]
        var expectedCancels = 0
        for action in cancelActions {
            if model?.state.editingVehicle == nil {
                model?.send(.editRequested(car1.id))
            }
            model?.send(.specificationCatalogSearchRequested(query: nil, currentProfile: car1))
            _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }
            model?.send(action)
            expectedCancels += 1
            _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.cancellationCount == expectedCancels }
            lookupPort.resumeOldest(with: .failure(CancellationError()))
            if case .identifyRequested = action {
                _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
                    model?.state.phase == .confirmingIdentification
                }
                model?.send(.registrationCancelled)
            } else if case .vehicleSaved = action {
                _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil {
                    model?.state.phase == .idle && model?.state.isSaving == false
                }
            } else if model?.state.editingVehicle != nil {
                model?.send(.editCancelled)
            }
            await VehicleSpecificationLookupTestSupport.settle()
        }

        model?.send(.manualRegistrationRequested)
        model?.send(.specificationLookupSheetPresented(currentProfile: nil))
        model?.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: nil))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.pendingCount == 1 }
        model?.send(.registrationCancelled)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.cancellationCount == 1 }
        ocrPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()

        weak var weakModel = model
        let queriesBeforeDeinit = lookupPort.recordedQueries.count
        model?.send(.manualRegistrationRequested)
        model?.send(.specificationCatalogSearchRequested(query: nil, currentProfile: nil))
        model = nil
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertNil(weakModel)
        XCTAssertEqual(lookupPort.recordedQueries.count, queriesBeforeDeinit)
    }

    /// 前面復帰やピッカー戻り時の `refreshRequested`、および先行読込完了が編集中ドラフトや差分プレビューを壊さないことを検証します。
    ///
    /// 責務: OS ライフサイクル上の再同期通知でも `editingVehicle`・補完シート・差分プレビュー・`editingSessionID` を保持します。
    func testRefreshRequestedAndInFlightLoadDoNotOverwriteDraftOrDiffPreviewDuringEditingOrLookup() async {
        let repo = ControllableVehicleRepository()
        let saved = VehicleProfile(vin: "VIN-1", name: "Original Name", manufacturer: "Subaru")
        let updatedRemote = VehicleProfile(id: saved.id, vin: "VIN-1", name: "Remote Overwrite", manufacturer: "Other")
        repo.vehiclesByAccount["acc-1"] = [saved]
        repo.heldLoadAccounts.insert("acc-1")

        let model = VehicleSpecificationLookupTestSupport.makeModel(repository: repo)
        model.send(.accountIdentifierChanged("acc-1"))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { repo.loadContinuation(for: "acc-1") != nil }
        repo.resumeLoad(for: "acc-1", with: .success([saved]))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { model.state.hasLoadedVehicles }

        repo.vehiclesByAccount["acc-1"] = [updatedRemote]
        model.send(.editRequested(saved.id))
        let sessionID = model.state.editingSessionID
        let suggestion = VehicleSpecificationSuggestion(engineModel: "FA24", sourceKind: .offlineCatalog, confidence: .high)
        model.send(.specificationLookupSheetPresented(currentProfile: saved))
        model.send(.specificationSuggestionSelected(suggestion, currentProfile: saved))

        model.send(.refreshRequested)
        await VehicleSpecificationLookupTestSupport.settle()
        XCTAssertEqual(repo.loadCalls, ["acc-1"])
        XCTAssertEqual(model.state.editingSessionID, sessionID)
        XCTAssertEqual(model.state.editingVehicle, saved)
        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertNotNil(model.state.specificationLookup.diffPreview)

        model.send(.editCancelled)
        model.send(.refreshRequested)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { repo.loadContinuation(for: "acc-1") != nil }
        model.send(.editRequested(saved.id))
        model.send(.specificationLookupSheetPresented(currentProfile: saved))
        repo.resumeLoad(for: "acc-1", with: .success([updatedRemote]))
        await VehicleSpecificationLookupTestSupport.settle()

        XCTAssertEqual(model.state.editingVehicle, saved)
        XCTAssertTrue(model.state.specificationLookup.isSheetPresented)
        XCTAssertEqual(model.state.phase, .editing)
    }

    /// ポート `await` サスペンド中にモデル参照が解放された際、`deinit` が即座に走りタスクをキャンセルすることを検証します。
    ///
    /// 責務: `Task` 待機中に `self` を強保持しない構造により、辞書検索・OCR・構造化抽出が遅延なくキャンセルされることを確認します。
    func testDeinitImmediatelyCancelsSuspendedLookupOCRAndExtractionTasks() async {
        let lookupPort = ControllableVehicleSpecificationLookupPort()
        lookupPort.holds = true
        var catalogModel: VehicleManagementModel? = VehicleSpecificationLookupTestSupport.makeModel(lookupPort: lookupPort)
        weak var weakCatalogModel = catalogModel
        catalogModel?.send(.manualRegistrationRequested)
        catalogModel?.send(.specificationCatalogSearchRequested(query: nil, currentProfile: nil))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.pendingCount == 1 }

        catalogModel = nil
        XCTAssertNil(weakCatalogModel)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { lookupPort.cancellationCount == 1 }
        lookupPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()

        let ocrPort = ControllableVehicleDocumentOCRPort()
        ocrPort.holds = true
        let extractionPort = ControllableVehicleSpecificationExtractionPort()
        extractionPort.holds = true

        var ocrModel: VehicleManagementModel? = VehicleSpecificationLookupTestSupport.makeModel(
            ocrPort: ocrPort,
            extractionPort: extractionPort
        )
        weak var weakOCRModel = ocrModel
        ocrModel?.send(.manualRegistrationRequested)
        ocrModel?.send(.specificationLookupSheetPresented(currentProfile: nil))
        ocrModel?.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .image), currentProfile: nil))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.pendingCount == 1 }

        ocrModel = nil
        XCTAssertNil(weakOCRModel)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { ocrPort.cancellationCount == 1 }
        ocrPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()

        ocrPort.holds = false
        var extractModel: VehicleManagementModel? = VehicleSpecificationLookupTestSupport.makeModel(
            ocrPort: ocrPort,
            extractionPort: extractionPort
        )
        weak var weakExtractModel = extractModel
        extractModel?.send(.manualRegistrationRequested)
        extractModel?.send(.specificationLookupSheetPresented(currentProfile: nil))
        extractModel?.send(.specificationDocumentOCRRequested(source: .data(Data([1]), kind: .pdf), currentProfile: nil))
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.pendingCount == 1 }

        extractModel = nil
        XCTAssertNil(weakExtractModel)
        _ = await VehicleSpecificationLookupTestSupport.assertWaitUntil { extractionPort.cancellationCount == 1 }
        extractionPort.resumeOldest(with: .failure(CancellationError()))
        await VehicleSpecificationLookupTestSupport.settle()
    }
}
