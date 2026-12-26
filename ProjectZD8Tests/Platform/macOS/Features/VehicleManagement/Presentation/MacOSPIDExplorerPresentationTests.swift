#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSPIDExplorerPresentation` の全公開 API・優先順・境界値・シート表示仕様を検証します。
@MainActor
final class MacOSPIDExplorerPresentationTests: XCTestCase {
    /// `InlineBanner` 各ケースの属性と、優先順・空白トリミング整形を検証します。
    ///
    /// 責務: エラー・停止警告・通知の優先順位と、空白のみのキー除外が崩れないことを確認します。
    func testInlineBannerPropertiesAndPriorityOrder() {
        let errorBanner = MacOSPIDExplorerPresentation.InlineBanner.error("err.key")
        XCTAssertEqual(errorBanner.messageKey, "err.key")
        XCTAssertEqual(errorBanner.tone, .criticalRed)
        XCTAssertEqual(errorBanner.symbolName, "xmark.octagon.fill")

        let warningBanner = MacOSPIDExplorerPresentation.InlineBanner.warning("warn.key")
        XCTAssertEqual(warningBanner.messageKey, "warn.key")
        XCTAssertEqual(warningBanner.tone, .warningOrange)
        XCTAssertEqual(warningBanner.symbolName, "exclamationmark.triangle.fill")

        let noticeBanner = MacOSPIDExplorerPresentation.InlineBanner.notice("notice.key")
        XCTAssertEqual(noticeBanner.messageKey, "notice.key")
        XCTAssertEqual(noticeBanner.tone, .accentCyan)
        XCTAssertEqual(noticeBanner.symbolName, "checkmark.circle.fill")

        XCTAssertEqual(MacOSPIDExplorerPresentation.inlineBanner(errorKey: " e1 ", stopNoticeKey: "w1", noticeKey: "n1"), .error("e1"))
        XCTAssertEqual(MacOSPIDExplorerPresentation.inlineBanner(errorKey: "  \n ", stopNoticeKey: " w1 ", noticeKey: "n1"), .warning("w1"))
        XCTAssertEqual(MacOSPIDExplorerPresentation.inlineBanner(errorKey: nil, stopNoticeKey: "", noticeKey: " n1 "), .notice("n1"))
        XCTAssertNil(MacOSPIDExplorerPresentation.inlineBanner(errorKey: " ", stopNoticeKey: "\t", noticeKey: nil))

        var state = PIDExplorerState()
        state.inlineErrorKey = "state.err"
        state.discoveryStopNoticeKey = "state.stop"
        state.inlineNoticeKey = "state.notice"
        XCTAssertEqual(MacOSPIDExplorerPresentation.mainInlineBanner(for: state), .error("state.err"))

        state.inlineErrorKey = nil
        XCTAssertEqual(MacOSPIDExplorerPresentation.mainInlineBanner(for: state), .warning("state.stop"))

        state.discoveryStopNoticeKey = nil
        XCTAssertEqual(MacOSPIDExplorerPresentation.mainInlineBanner(for: state), .notice("state.notice"))
    }

    /// `formulaPreviewBanner(for:)` が範囲外警告・成功・失敗の各分岐を適切に整形することを検証します。
    ///
    /// 責務: 範囲外警告をオレンジ警告、通常成功を非表示、評価失敗をエラーとして返すことを確認します。
    func testFormulaPreviewBannerBranches() {
        let outOfRange = PIDFormulaEditorPresentation.PreviewResult(
            isSuccess: true, formattedValueText: "999", numericValue: 999, valueOutcome: .invalidValue,
            isOutOfRangeWarning: true, errorKey: "pid_explorer.formula.warning.out_of_range", byteChips: []
        )
        XCTAssertEqual(MacOSPIDExplorerPresentation.formulaPreviewBanner(for: outOfRange), .warning("pid_explorer.formula.warning.out_of_range"))

        let success = PIDFormulaEditorPresentation.PreviewResult(
            isSuccess: true, formattedValueText: "100", numericValue: 100, valueOutcome: .decodedValid,
            isOutOfRangeWarning: false, errorKey: nil, byteChips: []
        )
        XCTAssertNil(MacOSPIDExplorerPresentation.formulaPreviewBanner(for: success))

        let failed = PIDFormulaEditorPresentation.PreviewResult(
            isSuccess: false, formattedValueText: nil, numericValue: nil, valueOutcome: .decodeFailure,
            isOutOfRangeWarning: false, errorKey: "pid_explorer.formula.error.division_by_zero", byteChips: []
        )
        XCTAssertEqual(MacOSPIDExplorerPresentation.formulaPreviewBanner(for: failed), .error("pid_explorer.formula.error.division_by_zero"))

        let failedWithoutKey = PIDFormulaEditorPresentation.PreviewResult(
            isSuccess: false, formattedValueText: nil, numericValue: nil, valueOutcome: .decodeFailure,
            isOutOfRangeWarning: false, errorKey: nil, byteChips: []
        )
        XCTAssertNil(MacOSPIDExplorerPresentation.formulaPreviewBanner(for: failedWithoutKey))
    }

    /// データ元 3 種バッジと `experimental` 警告バナー仕様を検証します。
    ///
    /// 責務: 公式・コミュニティ承認・端末独自の固定順・配色・SF Symbol・件数反映と警告バナーキーを確認します。
    func testOriginBadgesAndExperimentalWarningBanner() {
        let summary = PIDExplorerState.DataOriginSummary(officialAdminCount: 3, communityApprovedCount: 5, localCustomCount: 2)
        let badges = MacOSPIDExplorerPresentation.originBadges(from: summary)
        XCTAssertEqual(badges.count, 3)

        XCTAssertEqual(badges[0].id, .officialAdmin)
        XCTAssertEqual(badges[0].titleKey, "pid_explorer.origin.official_admin")
        XCTAssertEqual(badges[0].shortLabelKey, "pid_explorer.origin.short.official_admin")
        XCTAssertEqual(badges[0].symbolName, "checkmark.seal.fill")
        XCTAssertEqual(badges[0].tone, .accentCyan)
        XCTAssertEqual(badges[0].count, 3)

        XCTAssertEqual(badges[1].id, .communityApproved)
        XCTAssertEqual(badges[1].titleKey, "pid_explorer.origin.community_approved")
        XCTAssertEqual(badges[1].shortLabelKey, "pid_explorer.origin.short.community_approved")
        XCTAssertEqual(badges[1].symbolName, "person.2.badge.gearshape.fill")
        XCTAssertEqual(badges[1].tone, .healthyGreen)
        XCTAssertEqual(badges[1].count, 5)

        XCTAssertEqual(badges[2].id, .localCustom)
        XCTAssertEqual(badges[2].titleKey, "pid_explorer.origin.local_custom")
        XCTAssertEqual(badges[2].shortLabelKey, "pid_explorer.origin.short.local_custom")
        XCTAssertEqual(badges[2].symbolName, "wrench.and.screwdriver.fill")
        XCTAssertEqual(badges[2].tone, .neutral)
        XCTAssertEqual(badges[2].count, 2)

        XCTAssertEqual(MacOSPIDExplorerPresentation.originBadge(for: .officialAdmin).count, 0)

        let state = PIDExplorerState()
        let banner = MacOSPIDExplorerPresentation.experimentalWarningBanner(for: state)
        XCTAssertEqual(banner.badgeKey, "pid_explorer.badge.experimental")
        XCTAssertEqual(banner.titleKey, "pid_explorer.banner.experimental_title")
        XCTAssertEqual(banner.messageKey, state.experimentalWarningBannerKey)
        XCTAssertEqual(banner.tone, .warningOrange)
        XCTAssertEqual(banner.symbolName, "exclamationmark.triangle.fill")
    }

    /// `ToolbarState` の探索開始／停止・観測リセット・新規ドラフトの有効境界を検証します。
    ///
    /// 責務: 車両・終端・サンプリング対象の 3 条件および探索中／候補有無によるボタン切替を確認します。
    func testToolbarStateDiscoveryAndResetAvailability() {
        let vehicleID = VehicleID()
        let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.test", displayName: "EX")
        let target = PIDDiscoverySamplingTarget(service: 0x01, pid: 0x0C)
        let candidate = PIDDiscoveryCandidate(
            service: 0x01, pid: 0x0C, distinctValueCount: 2, changeCount: 1, sampleCount: 2, latestHexPayload: [0x1F, 0x40]
        )

        var readyState = PIDExplorerState(
            selectedVehicleID: vehicleID, selectedEndpoint: endpoint,
            candidates: [candidate], selectedSamplingTargets: [target]
        )
        let readyToolbar = MacOSPIDExplorerPresentation.ToolbarState(state: readyState)
        XCTAssertEqual(readyToolbar.discoveryItem.id, readyToolbar.discoveryItem.accessibilityIdentifier)
        XCTAssertEqual(readyToolbar.discoveryItem.titleKey, "pid_explorer.toolbar.start_discovery")
        XCTAssertEqual(readyToolbar.discoveryItem.symbolName, "play.fill")
        XCTAssertTrue(readyToolbar.discoveryItem.isProminent)
        XCTAssertTrue(readyToolbar.discoveryItem.isEnabled)
        XCTAssertEqual(readyToolbar.discoveryItem.action, .toggleDiscovery(isActive: false))
        XCTAssertTrue(readyToolbar.resetItem.isEnabled)
        XCTAssertTrue(readyToolbar.newDraftItem.isEnabled)
        XCTAssertEqual(readyToolbar.newDraftItem.action, .beginNewDraft)

        readyState.selectedSamplingTargets = []
        XCTAssertFalse(MacOSPIDExplorerPresentation.ToolbarState(state: readyState).discoveryItem.isEnabled)

        readyState.selectedSamplingTargets = [target]
        readyState.selectedEndpoint = nil
        XCTAssertFalse(MacOSPIDExplorerPresentation.ToolbarState(state: readyState).discoveryItem.isEnabled)

        readyState.selectedEndpoint = endpoint
        readyState.selectedVehicleID = nil
        XCTAssertFalse(MacOSPIDExplorerPresentation.ToolbarState(state: readyState).discoveryItem.isEnabled)

        readyState.isDiscoveryActive = true
        let activeToolbar = MacOSPIDExplorerPresentation.ToolbarState(state: readyState)
        XCTAssertEqual(activeToolbar.discoveryItem.titleKey, "pid_explorer.toolbar.stop_discovery")
        XCTAssertEqual(activeToolbar.discoveryItem.symbolName, "stop.fill")
        XCTAssertTrue(activeToolbar.discoveryItem.isEnabled)
        XCTAssertEqual(activeToolbar.discoveryItem.action, .toggleDiscovery(isActive: true))
        XCTAssertFalse(activeToolbar.resetItem.isEnabled)

        readyState.isDiscoveryActive = false
        readyState.candidates = []
        XCTAssertFalse(MacOSPIDExplorerPresentation.ToolbarState(state: readyState).resetItem.isEnabled)
    }

    /// `ToolbarState` のコミュニティ同期および独自 PID 投稿ボタンの表示条件を検証します。
    ///
    /// 責務: アカウント有無・同期中・下書き有無・送信中の各条件で項目有無と有効状態が一致することを確認します。
    func testToolbarStateSyncAndSubmitItemBranches() {
        let customConfirmed = makeCustomDefinition(displayName: "Oil Temp", isDraft: false)
        let customDraft = makeCustomDefinition(displayName: "Draft", isDraft: true)
        let confirmedEntry = makeCatalogItem(definition: customConfirmed.definition, custom: customConfirmed)
        let draftEntry = makeCatalogItem(definition: customDraft.definition, custom: customDraft)
        let officialDef = OBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, vehicleModelCode: "ZD8",
            nameKey: "pid.official", requiredByteCount: 2, formula: "A*256+B", unit: "deg",
            minimumValue: nil, maximumValue: nil, sourceURI: "https://example.com", revision: 1, originKind: .officialAdmin
        )
        let officialEntry = makeCatalogItem(definition: officialDef, custom: nil)

        var state = PIDExplorerState(accountIdentifier: "  ")
        let noAccountToolbar = MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: confirmedEntry)
        XCTAssertFalse(noAccountToolbar.syncItem.isEnabled)
        XCTAssertEqual(noAccountToolbar.allItems.count, 5)
        XCTAssertFalse(noAccountToolbar.submitItem?.isEnabled ?? true)
        XCTAssertEqual(noAccountToolbar.submitItem?.action, .submitSelectedCustomPID(customConfirmed.id))

        state.accountIdentifier = "apple-user-1"
        let readyToolbar = MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: confirmedEntry)
        XCTAssertTrue(readyToolbar.syncItem.isEnabled)
        XCTAssertTrue(readyToolbar.submitItem?.isEnabled ?? false)

        state.isSyncingCommunity = true
        state.submissionSheet.isSubmitting = true
        let busyToolbar = MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: confirmedEntry)
        XCTAssertFalse(busyToolbar.syncItem.isEnabled)
        XCTAssertFalse(busyToolbar.submitItem?.isEnabled ?? true)

        XCTAssertNil(MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: nil).submitItem)
        XCTAssertNil(MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: officialEntry).submitItem)
        XCTAssertNil(MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: draftEntry).submitItem)
        XCTAssertEqual(MacOSPIDExplorerPresentation.ToolbarState(state: state, selectedCatalogEntry: draftEntry).allItems.count, 4)
    }

    /// `resolvedSelection(current:in:)` の選択維持およびモード別フォールバック優先順を検証します。
    ///
    /// 責務: フィルタ除外や未保存状態変化に応じて有効行または先頭候補へ正規化されることを確認します。
    func testResolvedSelectionPreservesValidSelectionAndAppliesFallbacks() {
        let changedCand = PIDDiscoveryCandidate(
            service: 0x01, pid: 0x0C, distinctValueCount: 2, changeCount: 1, sampleCount: 2, latestHexPayload: [0x1F, 0x40]
        )
        let flatCand = PIDDiscoveryCandidate(
            service: 0x01, pid: 0x05, distinctValueCount: 1, changeCount: 0, sampleCount: 2, latestHexPayload: [0x85]
        )
        let hexEntry = PIDDiscoverySessionRawHexEntry(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8,
            distinctValueCount: 2, changeCount: 1, sampleCount: 2, latestHexPayload: [0x01, 0x02],
            hasExistingDefinition: false, lastObservedAt: Date()
        )
        let custom = makeCustomDefinition(displayName: "Boost", isDraft: false)
        let catalogEntry = makeCatalogItem(definition: custom.definition, custom: custom)

        var state = PIDExplorerState(
            mode: .liveDiscovery, changedOnlyFilter: true,
            candidates: [flatCand, changedCand], sessionHexEntries: [hexEntry], catalogEntries: [catalogEntry]
        )
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: .candidate(changedCand.id), in: state), .candidate(changedCand.id))
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: .candidate(flatCand.id), in: state), .candidate(changedCand.id))

        state.mode = .sessionHexLab
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: .sessionHex(hexEntry.id), in: state), .sessionHex(hexEntry.id))
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: nil, in: state), .sessionHex(hexEntry.id))

        state.sessionHexEntries = []
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: .catalogEntry(catalogEntry.id), in: state), .catalogEntry(catalogEntry.id))
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: .sessionHex("missing"), in: state), .catalogEntry(catalogEntry.id))

        state.catalogEntries = []
        state.candidates = []
        state.formulaDraft.editingCustomID = UUID()
        state.formulaDraft.isDirty = true
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: .newDraft, in: state), .newDraft)
        XCTAssertEqual(MacOSPIDExplorerPresentation.resolvedSelection(current: nil, in: state), .newDraft)

        state.formulaDraft.isDirty = false
        XCTAssertNil(MacOSPIDExplorerPresentation.resolvedSelection(current: .newDraft, in: state))
    }

    /// `selectedRowPresentation(for:in:)` の `nil` およびライブ探索候補行要約を検証します。
    ///
    /// 責務: 選択なし・不存在 ID・未選択候補・サンプリング選択済み候補の各フィールド一致を確認します。
    func testSelectedRowPresentationForNilAndCandidates() {
        let selected = PIDDiscoveryCandidate(
            service: 0x01, pid: 0x0C, distinctValueCount: 3, changeCount: 2, sampleCount: 5,
            latestHexPayload: [0x1A, 0xF8], isSelectedForSampling: true
        )
        let unselected = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, distinctValueCount: 1, changeCount: 0, sampleCount: 2,
            latestHexPayload: [0xFF], isSelectedForSampling: false
        )
        let state = PIDExplorerState(candidates: [selected, unselected])

        XCTAssertNil(MacOSPIDExplorerPresentation.selectedRowPresentation(for: nil, in: state))
        XCTAssertNil(MacOSPIDExplorerPresentation.selectedRowPresentation(for: .candidate("unknown"), in: state))

        let selectedRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .candidate(selected.id), in: state)
        XCTAssertEqual(selectedRow?.formattedCode, "01 0C")
        XCTAssertNil(selectedRow?.titleText)
        XCTAssertEqual(selectedRow?.titleFallbackKey, "pid_explorer.row.live_candidate")
        XCTAssertNil(selectedRow?.originBadge)
        XCTAssertEqual(selectedRow?.isExperimental, true)
        XCTAssertEqual(selectedRow?.sampleCount, 5)
        XCTAssertEqual(selectedRow?.distinctValueCount, 3)
        XCTAssertEqual(selectedRow?.latestHexText, "1A F8")
        XCTAssertEqual(selectedRow?.statusKey, "pid_explorer.row.sampling_selected")

        let unselectedRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .candidate(unselected.id), in: state)
        XCTAssertEqual(unselectedRow?.formattedCode, "7B0 / 22 1029")
        XCTAssertNil(unselectedRow?.statusKey)
    }

    /// `selectedRowPresentation(for:in:)` の過去セッション Hex 行要約を検証します。
    ///
    /// 責務: 未登録 Hex 行と既存定義付き Hex 行（由来バッジ・名称キー）および不存在 ID を確認します。
    func testSelectedRowPresentationForSessionHexEntries() {
        let unregistered = PIDDiscoverySessionRawHexEntry(
            service: 0x22, pid: 0x10D2, header: 0x7A3, responseHeader: 0x7AB,
            distinctValueCount: 4, changeCount: 3, sampleCount: 6, latestHexPayload: [0x76],
            hasExistingDefinition: false, originKind: nil, existingNameKey: nil, lastObservedAt: Date()
        )
        let registered = PIDDiscoverySessionRawHexEntry(
            service: 0x21, pid: 0x33, header: 0x7E0, responseHeader: 0x7E8,
            distinctValueCount: 2, changeCount: 1, sampleCount: 4, latestHexPayload: [0x10, 0x20],
            hasExistingDefinition: true, originKind: .communityApproved, existingNameKey: "pid.existing.name", lastObservedAt: Date()
        )
        let state = PIDExplorerState(sessionHexEntries: [unregistered, registered])

        XCTAssertNil(MacOSPIDExplorerPresentation.selectedRowPresentation(for: .sessionHex("missing"), in: state))

        let unregisteredRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .sessionHex(unregistered.id), in: state)
        XCTAssertEqual(unregisteredRow?.formattedCode, "7A3 / 22 10D2")
        XCTAssertEqual(unregisteredRow?.titleFallbackKey, "pid_explorer.row.unregistered_hex")
        XCTAssertNil(unregisteredRow?.originBadge)
        XCTAssertEqual(unregisteredRow?.statusKey, "pid_explorer.row.unregistered_badge")
        XCTAssertEqual(unregisteredRow?.latestHexText, "76")

        let registeredRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .sessionHex(registered.id), in: state)
        XCTAssertEqual(registeredRow?.titleFallbackKey, "pid.existing.name")
        XCTAssertEqual(registeredRow?.originBadge?.id, .communityApproved)
        XCTAssertNil(registeredRow?.statusKey)
    }

    /// `selectedRowPresentation(for:in:)` のカタログ行要約を検証します。
    ///
    /// 責務: 独自定義付きカタログ項目と公式定義項目でタイトル・サンプルHex・投稿状態・スコア数が正しく反映されることを確認します。
    func testSelectedRowPresentationForCatalogEntries() {
        let custom = makeCustomDefinition(
            displayName: "Oil Pressure", isDraft: false, sampleHexPayload: [0x12, 0xAB], submissionStatus: .pending
        )
        let score = PIDReliabilityScore(
            targetFormulaDigest: "abc", normalizedScore: 0.9, failureRate: 0.1,
            uniqueReporterCount: 3, referenceMeterVerifiedCount: 1, totalObservedSampleCount: 42, grade: .high
        )
        let customEntry = makeCatalogItem(definition: custom.definition, custom: custom, score: score)

        let officialDef = OBDPIDDefinition(
            service: 0x01, pid: 0x0C, nameKey: "pid.rpm", requiredByteCount: 2, formula: "(A*256+B)/4", unit: "rpm",
            minimumValue: 0, maximumValue: 8000, verificationStatus: .verified, sourceURI: "https://example.com", revision: 1, originKind: .officialAdmin
        )
        let officialEntry = makeCatalogItem(definition: officialDef, custom: nil)
        let state = PIDExplorerState(catalogEntries: [customEntry, officialEntry])

        XCTAssertNil(MacOSPIDExplorerPresentation.selectedRowPresentation(for: .catalogEntry("missing"), in: state))

        let customRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .catalogEntry(customEntry.id), in: state)
        XCTAssertEqual(customRow?.titleText, "Oil Pressure")
        XCTAssertEqual(customRow?.originBadge?.id, .localCustom)
        XCTAssertEqual(customRow?.isExperimental, true)
        XCTAssertEqual(customRow?.sampleCount, 42)
        XCTAssertEqual(customRow?.latestHexText, "12 AB")
        XCTAssertEqual(customRow?.statusKey, "pid_explorer.submission_status.pending")

        let officialRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .catalogEntry(officialEntry.id), in: state)
        XCTAssertNil(officialRow?.titleText)
        XCTAssertEqual(officialRow?.titleFallbackKey, "pid.rpm")
        XCTAssertEqual(officialRow?.originBadge?.id, .officialAdmin)
        XCTAssertEqual(officialRow?.isExperimental, false)
        XCTAssertNil(officialRow?.sampleCount)
        XCTAssertNil(officialRow?.latestHexText)
        XCTAssertNil(officialRow?.statusKey)
    }

    /// `selectedRowPresentation(for:in:)` の新規ドラフト（PID 16進解析・未保存バッジ）を検証します。
    ///
    /// 責務: `0x` 接頭辞・空白除去・不正文字列の PID 解析と、表示名／Hex／未保存フラグの反映を確認します。
    func testSelectedRowPresentationForNewDraft() {
        var state = PIDExplorerState()
        state.formulaDraft.service = 0x22
        state.formulaDraft.pidText = " 0x1029 "
        state.formulaDraft.displayName = "Custom Oil"
        state.formulaDraft.sampleHexText = "0F A0"
        state.formulaDraft.isDirty = true

        let row = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .newDraft, in: state)
        XCTAssertEqual(row?.formattedCode, "22 1029")
        XCTAssertEqual(row?.titleText, "Custom Oil")
        XCTAssertEqual(row?.titleFallbackKey, "pid_explorer.formula_lab.new_draft_title")
        XCTAssertEqual(row?.originBadge?.id, .localCustom)
        XCTAssertEqual(row?.latestHexText, "0F A0")
        XCTAssertEqual(row?.statusKey, "pid_explorer.formula_lab.unsaved_badge")

        state.formulaDraft.pidText = "ZZZ"
        state.formulaDraft.displayName = ""
        state.formulaDraft.sampleHexText = ""
        state.formulaDraft.isDirty = false
        let fallbackRow = MacOSPIDExplorerPresentation.selectedRowPresentation(for: .newDraft, in: state)
        XCTAssertEqual(fallbackRow?.formattedCode, "22 0000")
        XCTAssertNil(fallbackRow?.titleText)
        XCTAssertNil(fallbackRow?.latestHexText)
        XCTAssertNil(fallbackRow?.statusKey)
    }

    /// Screen #29 コミュニティ投稿 2 カラムシートのラベル群と送信可否境界を検証します。
    ///
    /// 責務: 転載禁止同意・匿名維持注記キーと、表示名／同意／送信中による `canSubmit` 判定を確認します。
    func testSubmissionSheetLabelsAndCanSubmitBoundaries() {
        var sheet = PIDExplorerState.SubmissionSheetState(
            displayName: "   ", hasAcceptedLicenseAttestation: true, isSubmitting: false
        )
        let blankNameLabels = MacOSPIDExplorerPresentation.submissionSheetLabels(for: sheet)
        XCTAssertEqual(blankNameLabels.sheetTitleKey, "pid_explorer.submission.title")
        XCTAssertEqual(blankNameLabels.leftColumnTitleKey, "pid_explorer.submission.column.definition_preview")
        XCTAssertEqual(blankNameLabels.rightColumnTitleKey, "pid_explorer.submission.column.metadata_form")
        XCTAssertEqual(blankNameLabels.licenseAttestationLabelKey, "pid_explorer.submission.license_attestation")
        XCTAssertEqual(blankNameLabels.anonymityRetentionNoteKey, "pid_explorer.submission.anonymity_retention_note")
        XCTAssertFalse(blankNameLabels.canSubmit)

        sheet.displayName = "Gear Temp"
        sheet.hasAcceptedLicenseAttestation = false
        XCTAssertFalse(MacOSPIDExplorerPresentation.submissionSheetLabels(for: sheet).canSubmit)

        sheet.hasAcceptedLicenseAttestation = true
        sheet.isSubmitting = true
        XCTAssertFalse(MacOSPIDExplorerPresentation.submissionSheetLabels(for: sheet).canSubmit)

        sheet.isSubmitting = false
        XCTAssertTrue(MacOSPIDExplorerPresentation.submissionSheetLabels(for: sheet).canSubmit)
    }

    /// Screen #29 信頼性報告 2 カラムシートのラベル群と送信可否境界を検証します。
    ///
    /// 責務: 匿名維持注記キーと、対象定義有無・観測サンプル数・送信中による `canSubmit` 判定を確認します。
    func testReliabilitySheetLabelsAndCanSubmitBoundaries() {
        let def = makeCustomDefinition(displayName: "ATF", isDraft: false).definition
        var sheet = PIDExplorerState.ReliabilityReportSheetState(
            targetDefinition: nil, observedSampleCount: 5, isSubmitting: false
        )
        let noTargetLabels = MacOSPIDExplorerPresentation.reliabilitySheetLabels(for: sheet)
        XCTAssertEqual(noTargetLabels.sheetTitleKey, "pid_explorer.report.title")
        XCTAssertEqual(noTargetLabels.leftColumnTitleKey, "pid_explorer.report.column.target_definition")
        XCTAssertEqual(noTargetLabels.rightColumnTitleKey, "pid_explorer.report.column.observation_form")
        XCTAssertEqual(noTargetLabels.anonymityRetentionNoteKey, "pid_explorer.report.anonymity_retention_note")
        XCTAssertFalse(noTargetLabels.canSubmit)

        sheet.targetDefinition = def
        sheet.observedSampleCount = 0
        XCTAssertFalse(MacOSPIDExplorerPresentation.reliabilitySheetLabels(for: sheet).canSubmit)

        sheet.observedSampleCount = 1
        sheet.isSubmitting = true
        XCTAssertFalse(MacOSPIDExplorerPresentation.reliabilitySheetLabels(for: sheet).canSubmit)

        sheet.isSubmitting = false
        XCTAssertTrue(MacOSPIDExplorerPresentation.reliabilitySheetLabels(for: sheet).canSubmit)
    }

    /// モード・観測結果・投稿審査状態・信頼性グレードの全列挙ケースに対する表示キー変換を検証します。
    ///
    /// 責務: `CaseIterable` 全ケースが一意かつ非空のローカライズキーへ変換されることを確認します。
    func testModeOutcomeSubmissionStatusAndReliabilityGradeKeys() {
        let modeKeys = PIDExplorerState.Mode.allCases.map(MacOSPIDExplorerPresentation.modeTitleKey(for:))
        XCTAssertEqual(Set(modeKeys), ["pid_explorer.mode.live_discovery", "pid_explorer.mode.session_hex_lab"])

        let outcomeKeys = PIDReliabilityReportOutcome.allCases.map(MacOSPIDExplorerPresentation.outcomeTitleKey(for:))
        XCTAssertEqual(outcomeKeys.count, 5)
        XCTAssertEqual(Set(outcomeKeys).count, 5)

        let submissionKeys = CommunitySubmissionStatus.allCases.map(MacOSPIDExplorerPresentation.submissionStatusKey(for:))
        XCTAssertEqual(submissionKeys.count, 4)
        XCTAssertEqual(Set(submissionKeys).count, 4)

        let gradeKeys = PIDReliabilityGrade.allCases.map(MacOSPIDExplorerPresentation.reliabilityGradeKey(for:))
        XCTAssertEqual(gradeKeys.count, 4)
        XCTAssertEqual(Set(gradeKeys).count, 4)
    }

    /// テスト用の `CatalogEntryItem` を生成します。
    ///
    /// 責務: 重複解決済みカタログ表現と信頼性スコアを組み合わせたテスト入力を構築します。
    private func makeCatalogItem(
        definition: OBDPIDDefinition,
        custom: CustomOBDPIDDefinition?,
        score: PIDReliabilityScore? = nil
    ) -> PIDExplorerState.CatalogEntryItem {
        let resolved = SynchronizeCommunityPIDUseCase.ResolvedPIDCatalogEntry(
            definition: definition, customDefinition: custom, isPromotedLocalDuplicate: false, supersededLocalDefinitions: []
        )
        return PIDExplorerState.CatalogEntryItem(resolved: resolved, reliabilityScore: score)
    }

    /// テスト用の端末独自 PID エンティティを生成します。
    ///
    /// 責務: `CustomOBDPIDDefinition.makeLocalOBDPIDDefinition` を用いた安全な独自定義を構築します。
    private func makeCustomDefinition(
        displayName: String,
        isDraft: Bool,
        sampleHexPayload: [UInt8] = [0x10],
        submissionStatus: CommunitySubmissionStatus = .notSubmitted
    ) -> CustomOBDPIDDefinition {
        let def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, vehicleModelCode: "ZD8",
            requiredByteCount: 1, formula: "A", unit: "C", minimumValue: -40, maximumValue: 200
        )
        return CustomOBDPIDDefinition(
            accountIdentifier: "apple-user-1", definition: def, displayName: displayName,
            sampleHexPayload: sampleHexPayload, isDraft: isDraft, communitySubmissionStatus: submissionStatus
        )
    }
}
#endif
