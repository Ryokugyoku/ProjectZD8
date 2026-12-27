#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSPIDExplorerHeaderPresentation` の公開 API・分岐・境界値・アクション変換を検証します。
@MainActor
final class MacOSPIDExplorerHeaderPresentationTests: XCTestCase {
    /// `selectedCatalogEntry(for:in:)` が `.catalogEntry` 選択時のみ一致項目を返し、他種別や未一致時は `nil` を返すことを検証します。
    ///
    /// 責務: 複数カタログ項目からの ID 一致解決と、`.candidate`/`.sessionHex`/`.newDraft`/`nil`/未一致/空一覧の境界を確認します。
    func testSelectedCatalogEntryResolutionAndNonMatchingCases() {
        let firstCustom = makeCustomDefinition(displayName: "Oil Temp", isDraft: false)
        let secondCustom = makeCustomDefinition(displayName: "Boost Draft", isDraft: true, pid: 0x1030)
        let firstEntry = makeCatalogItem(definition: firstCustom.definition, custom: firstCustom)
        let secondEntry = makeCatalogItem(definition: secondCustom.definition, custom: secondCustom)

        let state = PIDExplorerState(catalogEntries: [firstEntry, secondEntry])

        let resolvedFirst = MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(
            for: .catalogEntry(firstEntry.id),
            in: state
        )
        XCTAssertEqual(resolvedFirst, firstEntry)

        let resolvedSecond = MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(
            for: .catalogEntry(secondEntry.id),
            in: state
        )
        XCTAssertEqual(resolvedSecond, secondEntry)

        XCTAssertNil(MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(for: .catalogEntry("missing-id"), in: state))
        XCTAssertNil(MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(for: .candidate("01:0C"), in: state))
        XCTAssertNil(MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(for: .sessionHex("22:1029"), in: state))
        XCTAssertNil(MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(for: .newDraft, in: state))
        XCTAssertNil(MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(for: nil, in: state))

        let emptyState = PIDExplorerState()
        XCTAssertNil(
            MacOSPIDExplorerHeaderPresentation.selectedCatalogEntry(
                for: .catalogEntry(firstEntry.id),
                in: emptyState
            )
        )
    }

    /// `makeHeaderContent(state:selection:hasCloseHandler:)` の基本定数・閉じるボタン表示可否・空状態境界を検証します。
    ///
    /// 責務: タイトルキー・閉じるボタン識別子・`hasCloseHandler` 連動および初期状態でのツールバー有効状態を保証します。
    func testMakeHeaderContentCloseButtonAndEmptyStateDefaults() {
        let emptyState = PIDExplorerState()

        let sheetHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: emptyState,
            selection: nil,
            hasCloseHandler: true
        )
        XCTAssertEqual(sheetHeader.titleKey, "pid_explorer.title")
        XCTAssertEqual(sheetHeader.closeTitleKey, "common.close")
        XCTAssertEqual(sheetHeader.closeAccessibilityIdentifier, "macos-pid-explorer-sheet-close")
        XCTAssertTrue(sheetHeader.showsCloseButton)
        XCTAssertFalse(sheetHeader.toolbarState.discoveryItem.isEnabled)
        XCTAssertFalse(sheetHeader.toolbarState.resetItem.isEnabled)
        XCTAssertFalse(sheetHeader.toolbarState.syncItem.isEnabled)
        XCTAssertTrue(sheetHeader.toolbarState.newDraftItem.isEnabled)
        XCTAssertNil(sheetHeader.toolbarState.submitItem)
        XCTAssertEqual(sheetHeader.toolbarState.allItems.count, 4)

        let embeddedHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: emptyState,
            selection: nil,
            hasCloseHandler: false
        )
        XCTAssertFalse(embeddedHeader.showsCloseButton)
        XCTAssertNotEqual(sheetHeader, embeddedHeader)
    }

    /// `makeHeaderContent(state:selection:hasCloseHandler:)` が左ペイン選択と探索状態に応じて投稿ボタンや探索ボタンを切り替えることを検証します。
    ///
    /// 責務: 確定独自 PID・下書き独自 PID・公式定義・他種別選択と探索中／未接続状態の連動を確認します。
    func testMakeHeaderContentSelectionAndDiscoveryStatePropagation() {
        let confirmedCustom = makeCustomDefinition(displayName: "Oil Temp", isDraft: false)
        let draftCustom = makeCustomDefinition(displayName: "Draft Temp", isDraft: true, pid: 0x1031)
        let confirmedEntry = makeCatalogItem(definition: confirmedCustom.definition, custom: confirmedCustom)
        let draftEntry = makeCatalogItem(definition: draftCustom.definition, custom: draftCustom)
        let officialDef = OBDPIDDefinition(
            service: 0x01, pid: 0x0C, nameKey: "pid.rpm", requiredByteCount: 2,
            formula: "(A*256+B)/4", unit: "rpm", minimumValue: 0, maximumValue: 8000,
            sourceURI: "https://example.com", revision: 1, originKind: .officialAdmin
        )
        let officialEntry = makeCatalogItem(definition: officialDef, custom: nil)

        var state = PIDExplorerState(
            accountIdentifier: "apple-user-1",
            selectedVehicleID: VehicleID(),
            selectedEndpoint: OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "EX"),
            selectedSamplingTargets: [PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C)],
            catalogEntries: [confirmedEntry, draftEntry, officialEntry]
        )

        let confirmedHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: state,
            selection: .catalogEntry(confirmedEntry.id),
            hasCloseHandler: true
        )
        XCTAssertTrue(confirmedHeader.toolbarState.discoveryItem.isEnabled)
        XCTAssertEqual(confirmedHeader.toolbarState.discoveryItem.action, .toggleDiscovery(isActive: false))
        XCTAssertTrue(confirmedHeader.toolbarState.syncItem.isEnabled)
        XCTAssertEqual(confirmedHeader.toolbarState.allItems.count, 5)
        XCTAssertTrue(confirmedHeader.toolbarState.submitItem?.isEnabled ?? false)
        XCTAssertEqual(confirmedHeader.toolbarState.submitItem?.action, .submitSelectedCustomPID(confirmedCustom.id))

        let draftHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: state,
            selection: .catalogEntry(draftEntry.id),
            hasCloseHandler: true
        )
        XCTAssertNil(draftHeader.toolbarState.submitItem)
        XCTAssertEqual(draftHeader.toolbarState.allItems.count, 4)

        let officialHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: state,
            selection: .catalogEntry(officialEntry.id),
            hasCloseHandler: true
        )
        XCTAssertNil(officialHeader.toolbarState.submitItem)

        let missingHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: state,
            selection: .catalogEntry("missing"),
            hasCloseHandler: true
        )
        XCTAssertNil(missingHeader.toolbarState.submitItem)

        state.isDiscoveryActive = true
        let activeHeader = MacOSPIDExplorerHeaderPresentation.makeHeaderContent(
            state: state,
            selection: .newDraft,
            hasCloseHandler: false
        )
        XCTAssertFalse(activeHeader.showsCloseButton)
        XCTAssertEqual(activeHeader.toolbarState.discoveryItem.action, .toggleDiscovery(isActive: true))
        XCTAssertFalse(activeHeader.toolbarState.resetItem.isEnabled)
        XCTAssertNil(activeHeader.toolbarState.submitItem)
    }

    /// `dispatchPlan(for:)` が全ツールバー操作ケースを正しい `PIDExplorerAction` と `.newDraft` 選択方針へ変換することを検証します。
    ///
    /// 責務: 6 通りの操作入力すべてに対して期待される送出アクションと `selectsNewDraft` が一致することを確認します。
    func testDispatchPlanForAllToolbarActions() {
        let startPlan = MacOSPIDExplorerHeaderPresentation.dispatchPlan(for: .toggleDiscovery(isActive: false))
        XCTAssertEqual(
            startPlan,
            MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
                explorerAction: .startDiscovery,
                selectsNewDraft: false
            )
        )

        let stopPlan = MacOSPIDExplorerHeaderPresentation.dispatchPlan(for: .toggleDiscovery(isActive: true))
        XCTAssertEqual(
            stopPlan,
            MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
                explorerAction: .stopDiscovery,
                selectsNewDraft: false
            )
        )

        let resetPlan = MacOSPIDExplorerHeaderPresentation.dispatchPlan(for: .resetObservations)
        XCTAssertEqual(
            resetPlan,
            MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
                explorerAction: .resetDiscoveryObservations,
                selectsNewDraft: false
            )
        )

        let syncPlan = MacOSPIDExplorerHeaderPresentation.dispatchPlan(for: .refreshCommunity)
        XCTAssertEqual(
            syncPlan,
            MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
                explorerAction: .refreshCommunityCatalog(forceRefresh: true),
                selectsNewDraft: false
            )
        )

        let newDraftPlan = MacOSPIDExplorerHeaderPresentation.dispatchPlan(for: .beginNewDraft)
        XCTAssertEqual(
            newDraftPlan,
            MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
                explorerAction: .beginNewDraft,
                selectsNewDraft: true
            )
        )

        let customID = UUID()
        let submitPlan = MacOSPIDExplorerHeaderPresentation.dispatchPlan(for: .submitSelectedCustomPID(customID))
        XCTAssertEqual(
            submitPlan,
            MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
                explorerAction: .presentSubmissionSheet(customPIDID: customID),
                selectsNewDraft: false
            )
        )
    }

    /// `ActionDispatchPlan` の `Equatable` 実装が全比較分岐で一貫した真偽を返すことを検証します。
    ///
    /// 責務: `selectsNewDraft` 不一致・関連値不一致・アクション種別不一致・非対象アクション（`default` 分岐）が `false` になることを確認します。
    func testActionDispatchPlanEqualityBranches() {
        let uuidA = UUID()
        let uuidB = UUID()

        let startFalse = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(explorerAction: .startDiscovery, selectsNewDraft: false)
        let startTrue = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(explorerAction: .startDiscovery, selectsNewDraft: true)
        let stopFalse = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(explorerAction: .stopDiscovery, selectsNewDraft: false)
        XCTAssertNotEqual(startFalse, startTrue)
        XCTAssertNotEqual(startFalse, stopFalse)

        let syncForce = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
            explorerAction: .refreshCommunityCatalog(forceRefresh: true),
            selectsNewDraft: false
        )
        let syncNoForce = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
            explorerAction: .refreshCommunityCatalog(forceRefresh: false),
            selectsNewDraft: false
        )
        XCTAssertNotEqual(syncForce, syncNoForce)

        let submitA = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
            explorerAction: .presentSubmissionSheet(customPIDID: uuidA),
            selectsNewDraft: false
        )
        let submitA2 = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
            explorerAction: .presentSubmissionSheet(customPIDID: uuidA),
            selectsNewDraft: false
        )
        let submitB = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(
            explorerAction: .presentSubmissionSheet(customPIDID: uuidB),
            selectsNewDraft: false
        )
        XCTAssertEqual(submitA, submitA2)
        XCTAssertNotEqual(submitA, submitB)

        let nonHeaderA = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(explorerAction: .loadInitialData, selectsNewDraft: false)
        let nonHeaderB = MacOSPIDExplorerHeaderPresentation.ActionDispatchPlan(explorerAction: .loadInitialData, selectsNewDraft: false)
        XCTAssertNotEqual(nonHeaderA, nonHeaderB)
        XCTAssertNotEqual(startFalse, nonHeaderA)
    }

    /// テスト用の `CatalogEntryItem` を生成します。
    ///
    /// 責務: 重複解決済みカタログ表現から選択解決テスト用の項目を構築します。
    private func makeCatalogItem(
        definition: OBDPIDDefinition,
        custom: CustomOBDPIDDefinition?
    ) -> PIDExplorerState.CatalogEntryItem {
        let resolved = SynchronizeCommunityPIDUseCase.ResolvedPIDCatalogEntry(
            definition: definition,
            customDefinition: custom,
            isPromotedLocalDuplicate: false,
            supersededLocalDefinitions: []
        )
        return PIDExplorerState.CatalogEntryItem(resolved: resolved, reliabilityScore: nil)
    }

    /// テスト用の端末独自 PID エンティティを生成します。
    ///
    /// 責務: 確定済み・下書きを切り替え可能な独自定義を安全に構築します。
    private func makeCustomDefinition(
        displayName: String,
        isDraft: Bool,
        pid: UInt16 = 0x1029
    ) -> CustomOBDPIDDefinition {
        let def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22,
            pid: pid,
            header: 0x7B0,
            responseHeader: 0x7B8,
            vehicleModelCode: "ZD8",
            requiredByteCount: 1,
            formula: "A",
            unit: "C",
            minimumValue: -40,
            maximumValue: 200
        )
        return CustomOBDPIDDefinition(
            accountIdentifier: "apple-user-1",
            definition: def,
            displayName: displayName,
            sampleHexPayload: [0x10],
            isDraft: isDraft,
            communitySubmissionStatus: .notSubmitted
        )
    }
}
#endif
