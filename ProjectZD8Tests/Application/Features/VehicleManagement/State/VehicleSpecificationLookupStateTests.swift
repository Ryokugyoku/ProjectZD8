import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `VehicleSpecificationLookupState` のフェーズ判定および一時状態・セッションリセット動作を検証します。
@MainActor
final class VehicleSpecificationLookupStateTests: XCTestCase {
    /// `Phase.isBusy` が `.idle` のみ `false`、非同期処理中の全フェーズで `true` を返すことを検証します。
    ///
    /// 責務: 待機中と検索・OCR・構造化抽出各フェーズのビジー判定境界を確認します。
    func testPhaseIsBusyReflectsAsyncExecutionStates() {
        XCTAssertFalse(VehicleSpecificationLookupState.Phase.idle.isBusy)
        XCTAssertTrue(VehicleSpecificationLookupState.Phase.searchingCatalog.isBusy)
        XCTAssertTrue(VehicleSpecificationLookupState.Phase.searchingNHTSAVIN.isBusy)
        XCTAssertTrue(VehicleSpecificationLookupState.Phase.fetchingWebPage.isBusy)
        XCTAssertTrue(VehicleSpecificationLookupState.Phase.runningOCR.isBusy)
        XCTAssertTrue(VehicleSpecificationLookupState.Phase.extractingSpecification.isBusy)
    }

    /// `resetTransientLookupState` が一時状態を初期化しつつ世代番号と直近適用パッチを保持することを検証します。
    ///
    /// 責務: シート閉鎖やキャンセルで差分適用の完了通知履歴が失われないことを確認します。
    func testResetTransientLookupStatePreservesRevisionAndLastAppliedPatch() {
        let profile = VehicleProfile(vin: "JF1ZD8A0000000001", name: "BRZ")
        let suggestion = VehicleSpecificationSuggestion(
            manufacturer: "Subaru",
            sourceKind: .offlineCatalog,
            confidence: .high
        )
        let preview = VehicleSpecificationDiffPreview(currentProfile: profile, suggestion: suggestion)
        let patch = preview.makeDraftPatch()

        var state = VehicleSpecificationLookupState()
        state.isSheetPresented = true
        state.phase = .extractingSpecification
        state.suggestions = [suggestion]
        state.diffPreview = preview
        state.failureKey = "garage.spec_lookup.error.catalog"
        state.hasSearchedCatalog = true
        state.targetDraftProfile = profile
        state.specificationRevision = 3
        state.lastAppliedSpecificationPatch = patch

        state.resetTransientLookupState()

        XCTAssertFalse(state.isSheetPresented)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertTrue(state.suggestions.isEmpty)
        XCTAssertNil(state.diffPreview)
        XCTAssertNil(state.failureKey)
        XCTAssertFalse(state.hasSearchedCatalog)
        XCTAssertNil(state.targetDraftProfile)
        XCTAssertEqual(state.specificationRevision, 3)
        XCTAssertEqual(state.lastAppliedSpecificationPatch, patch)
    }

    /// `resetSession` が一時状態と直近適用パッチを初期化しつつ `specificationRevision` の単調増加性を保つことを検証します。
    ///
    /// 責務: 車両切替や編集終了後も世代番号が巻き戻らず、古いパッチだけ確実に破棄されることを確認します。
    func testResetSessionClearsPatchWhileKeepingMonotonicRevision() {
        let patch = VehicleSpecificationDraftPatch(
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
        var state = VehicleSpecificationLookupState()
        state.isSheetPresented = true
        state.phase = .searchingCatalog
        state.failureKey = "err"
        state.hasSearchedCatalog = true
        state.specificationRevision = 5
        state.lastAppliedSpecificationPatch = patch

        state.resetSession()

        XCTAssertFalse(state.isSheetPresented)
        XCTAssertEqual(state.phase, .idle)
        XCTAssertNil(state.failureKey)
        XCTAssertFalse(state.hasSearchedCatalog)
        XCTAssertNil(state.lastAppliedSpecificationPatch)
        XCTAssertEqual(state.specificationRevision, 5)
    }
}
