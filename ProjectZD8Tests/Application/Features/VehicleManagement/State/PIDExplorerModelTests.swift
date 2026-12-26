import CryptoKit
import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `PIDExplorerModel` と `PIDExplorerState` の探索・ドラフト保護・排他・投稿/報告・世代管理を検証します。
@MainActor
final class PIDExplorerModelTests: XCTestCase {
    private static let accountA = "account-pid-explorer-a"
    private static let accountB = "account-pid-explorer-b"
    private static let vehicleA = VehicleID(rawValue: UUID(uuidString: "A1000000-0000-0000-0000-000000000001")!)
    private static let vehicleB = VehicleID(rawValue: UUID(uuidString: "B1000000-0000-0000-0000-000000000002")!)
    private static let endpoint = OBDConnectionEndpoint(transport: .serial, systemIdentifier: "/dev/cu.zd8", displayName: "OBDLink")

    /// モード切替・変化ありフィルタ・個別選択16/17上限・手入力ターゲット検証を検証します。
    /// 責務: 16件上限の境界値と `changedOnlyFilter` の絞り込みを確認します。
    func testModesFiltersAndSamplingSelection16And17Boundary() throws {
        let sut = try makeSUT()
        sut.send(.endpointChanged(Self.endpoint))
        sut.send(.modeChanged(.sessionHexLab))
        XCTAssertEqual(sut.state.selectedEndpoint, Self.endpoint)
        XCTAssertEqual(sut.state.mode, .sessionHexLab)

        let changed = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1029, header: 0x7B0, distinctValueCount: 2, changeCount: 3, sampleCount: 4, latestHexPayload: [0x10]
        )
        let fixed = PIDDiscoveryCandidate(service: 0x01, pid: 0x05, distinctValueCount: 1, changeCount: 0, sampleCount: 4, latestHexPayload: [0x50])
        sut.state.candidates = [changed, fixed]
        XCTAssertEqual(sut.state.filteredCandidates, [changed])
        sut.send(.changedOnlyFilterChanged(false))
        XCTAssertEqual(sut.state.filteredCandidates, [changed, fixed])

        let targets = (0..<17).map { PIDDiscoverySamplingTarget(service: 0x22, pid: UInt16(0x1000 + $0), header: 0x7B0) }
        for target in targets.prefix(16) {
            sut.send(.toggleSamplingTarget(target))
            XCTAssertNil(sut.state.inlineErrorKey)
        }
        XCTAssertFalse(sut.state.canAddMoreSamplingTargets)
        sut.send(.toggleSamplingTarget(targets[16]))
        XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.selection_limit_exceeded")
        sut.send(.clearInlineMessages)
        XCTAssertNil(sut.state.inlineErrorKey)

        sut.send(.addSamplingTarget(service: 0x2E, pid: 0x01, header: 0x7E0, responseHeader: nil))
        XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.invalid_pid_format")
        sut.send(.toggleSamplingTarget(targets[0]))
        sut.send(.addSamplingTarget(service: 0x22, pid: 0x1000, header: 0x7B0, responseHeader: nil))
        XCTAssertEqual(sut.state.selectedSamplingTargets.count, 16)
        sut.send(.removeSamplingTarget(targets[1].request))
        XCTAssertEqual(sut.state.selectedSamplingTargets.count, 15)
        sut.send(.clearSamplingTargets)
        XCTAssertTrue(sut.state.selectedSamplingTargets.isEmpty)
    }

    /// 編集中ドラフトの非上書き保護（再読込・車両切替）と各プリフィル経路を検証します。
    /// 責務: `hasUnsavedDraft == true` 時に `.loadInitialData` / `.vehicleContextChanged` が編集内容を壊さないことを確認します。
    func testDraftProtectionPreservesUnsavedEditsAcrossReloadAndVehicleChange() throws {
        let sut = try makeSUT()
        sut.send(.accountIdentifierChanged(Self.accountA))
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))

        let hexEntry = PIDDiscoverySessionRawHexEntry(
            service: 0x22, pid: 0x1029, header: 0x7B0, responseHeader: 0x7B8, distinctValueCount: 3, changeCount: 2,
            sampleCount: 3, latestHexPayload: [0x01, 0x02], hasExistingDefinition: false, lastObservedAt: Date()
        )
        sut.send(.applySessionHexEntryToEditor(hexEntry))
        XCTAssertTrue(sut.state.hasUnsavedDraft)
        XCTAssertTrue(sut.state.formulaPreview.isSuccess)

        var customDraft = sut.state.formulaDraft
        customDraft.displayName = "Unsaved Oil Temp"; customDraft.formula = "A * 2"; customDraft.isDirty = true
        sut.send(.updateDraft(customDraft))
        sut.send(.loadInitialData)
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleB, modelCode: "ZN8"))
        XCTAssertEqual(sut.state.formulaDraft.displayName, "Unsaved Oil Temp")
        XCTAssertEqual(sut.state.formulaDraft.vehicleID, Self.vehicleA)
        XCTAssertEqual(sut.state.formulaDraft.vehicleModelCode, "ZD8")

        sut.send(.discardDraft)
        XCTAssertFalse(sut.state.hasUnsavedDraft)
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        XCTAssertEqual(sut.state.formulaDraft.vehicleID, Self.vehicleA)
        sut.send(.applyExternalHexToEditor(service: 0x01, pid: 0x0C, header: nil, responseHeader: nil, rawBytes: [0x1A, 0xF8]))
        XCTAssertEqual(sut.state.formulaDraft.vehicleModelCode, "")
        let cand = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x1030, header: 0x7B0, distinctValueCount: 2, changeCount: 1, sampleCount: 2, latestHexPayload: [0x40]
        )
        sut.send(.applyCandidateToEditor(cand))
        XCTAssertEqual(sut.state.formulaDraft.pidText, "1030")
        sut.send(.beginNewDraft)
        XCTAssertFalse(sut.state.hasUnsavedDraft)
    }

    /// ライブ探索の前提ガード・競合ガード・停止理由別エラー変換・`stopDiscoveryAndWait()` ドレイン完了を検証します。
    /// 責務: 競合時の `adapter_busy` 表示、異常停止理由ごとのエラー保持、`endSession()` 完了後の占有解放を確認します。
    func testLiveDiscoveryGuardsConflictStopReasonsAndDrainWait() async throws {
        var canStart = true; var allowOccupancy = true; var acquired: [UInt64] = []; var released: [UInt64] = []
        let ports = PIDExplorerPortsFake()
        let sut = try makeSUT(
            ports: ports, canStartDiscovery: { canStart },
            requestAdapterOccupancy: { gen in if allowOccupancy { acquired.append(gen); return true }; return false },
            releaseAdapterOccupancy: { released.append($0) }
        )
        sut.send(.startDiscovery); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.account_required")
        sut.send(.accountIdentifierChanged(Self.accountA))
        sut.send(.startDiscovery); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.vehicle_required")
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        sut.send(.startDiscovery); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.endpoint_unavailable")
        sut.send(.endpointChanged(Self.endpoint))
        sut.send(.startDiscovery); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.selection_empty")

        sut.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0)))
        canStart = false; sut.send(.startDiscovery); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.adapter_busy")
        canStart = true; allowOccupancy = false; sut.send(.startDiscovery)
        XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.adapter_busy")
        allowOccupancy = true

        let stopOutcomes: [(OBDPIDSpecificTransportOutcome, String?)] = [
            (.timedOut, "pid_explorer.discovery.stopped.timed_out"),
            (.transportFailure, "pid_explorer.discovery.stopped.transport_failure"),
            (.cancelled, nil)
        ]
        for (outcome, expectedKey) in stopOutcomes {
            ports.sampleHandler = { plan, _ in plan.targets.map { PIDDiscoverySamplingObservation(target: $0, outcome: outcome) } }
            sut.send(.startDiscovery)
            try await BLEBoundedWaiter.waitUntil("停止通知待機") { !sut.isPIDDiscoveryActive }
            XCTAssertEqual(sut.state.discoveryStopNoticeKey, expectedKey)
            XCTAssertEqual(sut.state.inlineErrorKey, expectedKey)
        }

        let endGate = AsyncStream<Void>.makeStream(); var iterator = endGate.stream.makeAsyncIterator(); var drained = false
        ports.sampleHandler = { plan, _ in
            try await Task.sleep(for: .milliseconds(5))
            return plan.targets.map { PIDDiscoverySamplingObservation(target: $0, outcome: .responded([0x55])) }
        }
        ports.endSessionHandler = { _ = await iterator.next(); drained = true }
        sut.send(.startDiscovery)
        try await BLEBoundedWaiter.waitUntil("探索稼働") { sut.state.isDiscoveryActive }
        let stopTask = Task { await sut.stopDiscoveryAndWait() }
        try await BLEBoundedWaiter.settle(polls: 10)
        XCTAssertFalse(drained)
        endGate.continuation.yield(); await stopTask.value
        XCTAssertTrue(drained); XCTAssertFalse(sut.isPIDDiscoveryActive); XCTAssertEqual(acquired.count, released.count)
    }

    /// 探索停止時・リセット時のスナップショット永続化と失敗非隠蔽を検証します。
    /// 責務: 正常時の保存・リセット通知と、永続化失敗時のエラーキー保持を確認します。
    func testStopAndResetDiscoveryPersistAndSurfaceErrors() async throws {
        let ports = PIDExplorerPortsFake()
        ports.sampleHandler = { plan, _ in plan.targets.map { PIDDiscoverySamplingObservation(target: $0, outcome: .responded([0x10])) } }
        let sut = try makeSUT(ports: ports)
        sut.send(.resetDiscoveryObservations); XCTAssertTrue(sut.state.candidates.isEmpty)

        sut.send(.accountIdentifierChanged(Self.accountA))
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        sut.send(.endpointChanged(Self.endpoint))
        sut.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0)))
        sut.send(.startDiscovery)
        try await BLEBoundedWaiter.waitUntil("候補受信") { !sut.state.candidates.isEmpty }
        sut.send(.stopDiscovery)
        try await BLEBoundedWaiter.waitUntil("停止完了") { !sut.isPIDDiscoveryActive }
        XCTAssertEqual(sut.state.candidates.count, 1)

        sut.send(.resetDiscoveryObservations)
        try await BLEBoundedWaiter.waitUntil("リセット完了") { sut.state.inlineNoticeKey == "pid_explorer.notice.discovery_reset" }
        XCTAssertTrue(sut.state.candidates.isEmpty)

        let failPorts = PIDExplorerPortsFake(); failPorts.sampleHandler = ports.sampleHandler
        let failingSUT = try makeSUT(ports: failPorts, snapshotRepo: UnavailablePIDDiscoverySnapshotRepository())
        failingSUT.send(.accountIdentifierChanged(Self.accountA))
        failingSUT.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        failingSUT.send(.endpointChanged(Self.endpoint))
        failingSUT.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0)))
        failingSUT.send(.startDiscovery)
        try await BLEBoundedWaiter.waitUntil("失敗系探索") { !failingSUT.state.candidates.isEmpty }
        failingSUT.send(.stopDiscovery)
        try await BLEBoundedWaiter.waitUntil("保存失敗エラー") { failingSUT.state.inlineErrorKey == "pid_explorer.error.save_failed" }
        failingSUT.send(.resetDiscoveryObservations)
        try await BLEBoundedWaiter.waitUntil("リセット失敗エラー") { failingSUT.state.inlineErrorKey == "pid_explorer.error.save_failed" }
    }

    /// 過去セッションHex抽出の正常系・権限エラー・世代管理による古い結果破棄を検証します。
    /// 責務: 連続要求時に先行タスクの遅延応答が最新結果を上書きしないことを確認します。
    func testExtractSessionHexFiltersAndDiscardsStaleGeneration() async throws {
        let ports = PIDExplorerPortsFake()
        let noPortSUT = try makeSUT(ports: ports, includeSessionHexPort: false)
        let session1 = ConnectionSessionID(); let session2 = ConnectionSessionID()
        noPortSUT.send(.extractSessionHex(sessionID: session1))
        XCTAssertEqual(noPortSUT.state.inlineErrorKey, "pid_explorer.error.account_required")
        noPortSUT.send(.accountIdentifierChanged(Self.accountA))
        noPortSUT.send(.extractSessionHex(sessionID: session1))
        XCTAssertEqual(noPortSUT.state.inlineErrorKey, "pid_explorer.error.hex_extraction_unavailable")

        let sut = try makeSUT(ports: ports); sut.send(.accountIdentifierChanged(Self.accountA))
        let gate1 = AsyncStream<Void>.makeStream(); var iter1 = gate1.stream.makeAsyncIterator()
        let staleEntry = PIDDiscoverySessionRawHexEntry(
            service: 0x22, pid: 0x1111, header: 0x7B0, distinctValueCount: 1, changeCount: 0,
            sampleCount: 1, latestHexPayload: [0xAA], hasExistingDefinition: false, lastObservedAt: Date()
        )
        let freshEntry = PIDDiscoverySessionRawHexEntry(
            service: 0x22, pid: 0x2222, header: 0x7B0, distinctValueCount: 3, changeCount: 2,
            sampleCount: 3, latestHexPayload: [0xBB], hasExistingDefinition: false, lastObservedAt: Date()
        )
        ports.hexHandler = { sid, _, _ in
            if sid == session1 { _ = await iter1.next(); return [staleEntry] }
            return [freshEntry, staleEntry]
        }
        sut.send(.extractSessionHex(sessionID: session1)); sut.send(.extractSessionHex(sessionID: session2))
        try await BLEBoundedWaiter.waitUntil("最新抽出完了") { !sut.state.isExtractingSessionHex }
        gate1.continuation.yield(); try await BLEBoundedWaiter.settle(polls: 10)
        XCTAssertEqual(sut.state.sessionHexEntries, [freshEntry, staleEntry])
        XCTAssertEqual(sut.state.filteredSessionHexEntries, [freshEntry])

        ports.hexHandler = { _, _, _ in throw PIDDiscoverySessionHexError.unauthorizedOrMissingSession }
        sut.send(.extractSessionHex(sessionID: session1))
        try await BLEBoundedWaiter.waitUntil("権限エラー表示") { sut.state.inlineErrorKey == "pid_explorer.error.session_unauthorized" }
    }

    /// 独自PIDの作成・更新・下書き確定・論理削除と入力/DBエラー伝播を検証します。
    /// 責務: 不正入力で保存が行われないこと、DB失敗時に成功へ潰さず `inlineErrorKey` を設定することを確認します。
    func testCustomPIDPersistenceLifecycleAndErrorPropagation() throws {
        let sut = try makeSUT()
        sut.send(.saveCustomPID(asDraft: true)); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.account_required")

        sut.send(.accountIdentifierChanged(Self.accountA))
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        sut.send(.beginNewDraft)
        var draft = sut.state.formulaDraft; draft.pidText = "ZZ"; sut.send(.updateDraft(draft))
        sut.send(.saveCustomPID(asDraft: true)); XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.invalid_pid_format")

        draft.pidText = "1029"; draft.headerText = "7B0"; draft.displayName = "Oil Temp"
        draft.unit = "C"; draft.sampleHexText = "50"; draft.formula = "A - 40"
        sut.send(.updateDraft(draft)); sut.send(.saveCustomPID(asDraft: true))
        XCTAssertEqual(sut.state.inlineNoticeKey, "pid_explorer.notice.draft_saved")
        let savedID = try XCTUnwrap(sut.state.customDefinitions.first?.id)

        sut.send(.editCustomDefinition(try XCTUnwrap(sut.state.customDefinitions.first)))
        var updated = sut.state.formulaDraft; updated.displayName = "Oil Temp V2"; sut.send(.updateDraft(updated))
        sut.send(.saveCustomPID(asDraft: true))
        XCTAssertEqual(sut.state.customDefinitions.first?.displayName, "Oil Temp V2")

        sut.send(.finalizeDraft(savedID)); XCTAssertEqual(sut.state.inlineNoticeKey, "pid_explorer.notice.custom_pid_saved")
        XCTAssertFalse(try XCTUnwrap(sut.state.customDefinitions.first?.isDraft))
        sut.send(.deleteCustomPID(savedID)); XCTAssertEqual(sut.state.inlineNoticeKey, "pid_explorer.notice.custom_pid_deleted")
        XCTAssertTrue(sut.state.customDefinitions.isEmpty); XCTAssertNil(sut.state.formulaDraft.editingCustomID)

        let failSUT = try makeSUT(customRepo: UnavailableCustomOBDPIDDefinitionRepository())
        failSUT.send(.accountIdentifierChanged(Self.accountA)); XCTAssertEqual(failSUT.state.inlineErrorKey, "pid_explorer.error.load_failed")
        let failDraft = PIDExplorerState.FormulaDraft(
            vehicleID: Self.vehicleA, service: 0x22, pidText: "1029", headerText: "7B0",
            vehicleModelCode: "ZD8", displayName: "Fail", formula: "A", unit: "C", isDirty: true
        )
        failSUT.send(.updateDraft(failDraft)); failSUT.send(.saveCustomPID(asDraft: false))
        XCTAssertEqual(failSUT.state.inlineErrorKey, "pid_explorer.error.save_failed"); XCTAssertFalse(failSUT.state.isSavingCustomPID)
    }

    /// コミュニティ投稿シートの開閉・検証エラー維持・正常投稿キュー投入を検証します。
    /// 責務: 失敗時はシートを閉じずシート内エラーを表示し、成功時のみキュー登録と `.pending` 状態遷移を行うことを確認します。
    func testCommunitySubmissionSheetValidationErrorsAndSuccess() throws {
        let sut = try makeSUT()
        sut.send(.accountIdentifierChanged(Self.accountA))
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        sut.send(.presentSubmissionSheet(customPIDID: UUID()))
        XCTAssertEqual(sut.state.inlineErrorKey, "pid_explorer.error.custom_pid_not_found")

        let draft = PIDExplorerState.FormulaDraft(
            vehicleID: Self.vehicleA, service: 0x22, pidText: "1029", headerText: "7B0",
            vehicleModelCode: "ZD8", displayName: "Steer", formula: "A", unit: "deg", sampleHexText: "20"
        )
        sut.send(.updateDraft(draft)); sut.send(.saveCustomPID(asDraft: false))
        let targetID = try XCTUnwrap(sut.state.customDefinitions.first?.id)

        let updateSheet: (String, Bool) -> Void = { hex, accepted in
            sut.send(.updateSubmissionSheet(
                displayName: "Steer", notes: "Check", sourceURI: "https://example.com/zd8",
                sampleHexText: hex, canonicalMetricKey: nil, category: nil, hasAcceptedLicenseAttestation: accepted
            ))
        }
        sut.send(.presentSubmissionSheet(customPIDID: targetID)); XCTAssertTrue(sut.state.submissionSheet.isPresented)
        updateSheet("A", true); sut.send(.submitCommunityPID)
        XCTAssertEqual(sut.state.submissionSheet.inlineErrorKey, "pid_explorer.formula.error.odd_hex_digits")
        XCTAssertTrue(sut.state.submissionSheet.isPresented)

        updateSheet("20", false); sut.send(.submitCommunityPID)
        XCTAssertEqual(sut.state.submissionSheet.inlineErrorKey, "pid_explorer.submission.error.license_required")

        updateSheet("20", true); sut.send(.submitCommunityPID)
        XCTAssertFalse(sut.state.submissionSheet.isPresented)
        XCTAssertEqual(sut.state.inlineNoticeKey, "pid_explorer.submission.notice.queued")
        XCTAssertEqual(sut.state.customDefinitions.first?.communitySubmissionStatus, .pending)

        sut.send(.presentSubmissionSheet(customPIDID: targetID)); sut.send(.dismissSubmissionSheet)
        XCTAssertFalse(sut.state.submissionSheet.isPresented)
    }

    /// 信頼性報告・カタログ重複優先解決・遠隔失敗表示・スコア取得の世代破棄を検証します。
    /// 責務: 報告失敗のシート内表示、成功時の同期/スコア反映、古い非同期スコア取得結果の破棄を確認します。
    func testReliabilityReportCatalogSummarySyncErrorAndScoreGeneration() async throws {
        let ports = PIDExplorerPortsFake(); let sut = try makeSUT(ports: ports)
        sut.send(.accountIdentifierChanged(Self.accountA))
        let makeDef: (UInt8, UInt16, UInt16?, String?, OBDPIDOriginKind) -> OBDPIDDefinition = { svc, pid, hdr, model, origin in
            OBDPIDDefinition(
                service: svc, pid: pid, header: hdr, vehicleModelCode: model, nameKey: "k-\(pid)", requiredByteCount: 1, formula: "A",
                unit: "C", minimumValue: 0, maximumValue: 100, verificationStatus: .verified, sourceURI: "https://example.com/\(pid)",
                revision: 1, originKind: origin
            )
        }
        sut.send(.presentReliabilityReportSheet(makeDef(0x01, 0x05, nil, nil, .officialAdmin)))
        sut.send(.updateReliabilityReportSheet(outcome: .successValid, hasReferenceMeterVerification: true, observedSampleCount: 5))
        sut.send(.submitReliabilityReport)
        XCTAssertEqual(sut.state.reliabilityReportSheet.inlineErrorKey, "pid_explorer.report.error.invalid_vehicle_model")
        XCTAssertTrue(sut.state.reliabilityReportSheet.isPresented)
        sut.send(.dismissReliabilityReportSheet); XCTAssertFalse(sut.state.reliabilityReportSheet.isPresented)

        let official = makeDef(0x22, 0x1029, 0x7B0, "ZD8", .officialAdmin)
        let community = makeDef(0x22, 0x1030, 0x7B0, "ZD8", .communityApproved)
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8", publicDefinitions: [official, community]))
        let draft = PIDExplorerState.FormulaDraft(
            vehicleID: Self.vehicleA, service: 0x22, pidText: "1040", headerText: "7B0",
            vehicleModelCode: "ZD8", displayName: "Local", formula: "A", unit: "C"
        )
        sut.send(.updateDraft(draft)); sut.send(.saveCustomPID(asDraft: false))
        XCTAssertEqual(sut.state.dataOriginSummary, .init(officialAdminCount: 1, communityApprovedCount: 1, localCustomCount: 1))
        XCTAssertEqual(sut.state.dataOriginSummary.totalCount, 3)

        let gate = AsyncStream<Void>.makeStream(); var iter = gate.stream.makeAsyncIterator(); var callIndex = 0
        ports.fetchReportsHandler = { _, digest, _, _, _ in
            callIndex += 1; let idx = callIndex
            if idx == 1 { _ = await iter.next() }
            return (0..<(idx == 1 ? 1 : 3)).map { i in
                CommunityPIDReliabilityReport(
                    definitionKey: official.definitionKey, vehicleModelCode: "ZD8",
                    signal: PIDReliabilitySignal(
                        reporterFingerprint: "fp-\(idx)-\(i)", outcome: .successValid,
                        hasReferenceMeterVerification: true, observedSampleCount: 10, reportedFormulaDigest: digest
                    )
                )
            }
        }
        sut.send(.loadReliabilityScore(for: official, forceRefresh: true))
        sut.send(.loadReliabilityScore(for: official, forceRefresh: true))
        try await BLEBoundedWaiter.waitUntil("2回目スコア反映") {
            sut.state.reliabilityScoresByDefinitionKey[official.definitionKey]?.uniqueReporterCount == 3
        }
        gate.continuation.yield(); try await BLEBoundedWaiter.settle(polls: 10)
        XCTAssertEqual(sut.state.reliabilityScoresByDefinitionKey[official.definitionKey]?.uniqueReporterCount, 3)

        sut.send(.presentReliabilityReportSheet(official)); sut.send(.submitReliabilityReport)
        XCTAssertFalse(sut.state.reliabilityReportSheet.isPresented)
        XCTAssertEqual(sut.state.inlineNoticeKey, "pid_explorer.report.notice.queued")

        ports.fetchSubmissionsHandler = { _ in throw CommunityPIDSubmissionRemoteError.rateLimited(retryAfterSeconds: 30, errorCode: "RL") }
        sut.send(.refreshCommunityCatalog(forceRefresh: true))
        try await BLEBoundedWaiter.waitUntil("レート制限エラー") { sut.state.inlineErrorKey == "pid_explorer.error.rate_limited" }
    }

    /// アカウント切替・ログアウト時の探索占有解放および車両切替時の旧車両保存・バッファ分離を検証します。
    /// 責務: 探索中のアカウント切替での占有解放と、車両A探索中/停止後の車両B切替で旧車両Aへ保存されBへ混入しないことを確認します。
    func testAccountSwitchAndSignOutIsolateStateAndReleaseOccupancy() async throws {
        var released: [UInt64] = []
        let ports = PIDExplorerPortsFake()
        ports.sampleHandler = { plan, _ in
            try await Task.sleep(for: .milliseconds(5))
            return plan.targets.map { PIDDiscoverySamplingObservation(target: $0, outcome: .responded([0x01])) }
        }
        let sut = try makeSUT(ports: ports, releaseAdapterOccupancy: { released.append($0) })
        sut.send(.accountIdentifierChanged("  \(Self.accountA)  ")); XCTAssertEqual(sut.state.accountIdentifier, Self.accountA)
        sut.send(.accountIdentifierChanged(Self.accountA))
        sut.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        sut.send(.endpointChanged(Self.endpoint))
        sut.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0)))
        sut.send(.startDiscovery); try await BLEBoundedWaiter.waitUntil("探索稼働") { sut.state.isDiscoveryActive }

        sut.send(.accountIdentifierChanged(Self.accountB))
        XCTAssertEqual(sut.state.accountIdentifier, Self.accountB); XCTAssertTrue(sut.state.candidates.isEmpty)
        try await BLEBoundedWaiter.waitUntil("占有解放") { released.count == 1 && ports.endSessionCount >= 1 }
        sut.send(.accountIdentifierChanged("   ")); XCTAssertNil(sut.state.accountIdentifier)

        let queue = try DatabaseQueue()
        let snapshotRepo = try GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let bCandidate = PIDDiscoveryCandidate(
            service: 0x22, pid: 0x2001, header: 0x7B0, distinctValueCount: 2, changeCount: 1, sampleCount: 2, latestHexPayload: [0x99]
        )
        try snapshotRepo.saveSnapshot([bCandidate], for: Self.accountA, vehicleID: Self.vehicleB)
        let vPorts = PIDExplorerPortsFake()
        vPorts.sampleHandler = { plan, _ in plan.targets.map { PIDDiscoverySamplingObservation(target: $0, outcome: .responded([0x11])) } }
        let vSUT = try makeSUT(ports: vPorts, snapshotRepo: snapshotRepo)
        vSUT.send(.accountIdentifierChanged(Self.accountA)); vSUT.send(.endpointChanged(Self.endpoint))
        vSUT.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        vSUT.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1029, header: 0x7B0)))
        vSUT.send(.startDiscovery); try await BLEBoundedWaiter.waitUntil("車両A候補受信") { !vSUT.state.candidates.isEmpty }

        vSUT.send(.vehicleContextChanged(vehicleID: Self.vehicleB, modelCode: "ZN8"))
        try await BLEBoundedWaiter.waitUntil("車両A停止保存完了") { !vSUT.isPIDDiscoveryActive }
        XCTAssertEqual(try snapshotRepo.candidates(for: Self.accountA, vehicleID: Self.vehicleA).map(\.pid), [0x1029])
        XCTAssertEqual(vSUT.state.candidates.map(\.pid), [0x2001])

        vSUT.send(.vehicleContextChanged(vehicleID: Self.vehicleA, modelCode: "ZD8"))
        vSUT.send(.toggleSamplingTarget(PIDDiscoverySamplingTarget(service: 0x22, pid: 0x1030, header: 0x7B0)))
        vSUT.send(.startDiscovery)
        try await BLEBoundedWaiter.waitUntil("車両A再探索受信") { vSUT.state.candidates.contains(where: { $0.pid == 0x1030 }) }
        vSUT.send(.stopDiscovery); try await BLEBoundedWaiter.waitUntil("車両A停止完了") { !vSUT.isPIDDiscoveryActive }

        vSUT.send(.vehicleContextChanged(vehicleID: Self.vehicleB, modelCode: "ZN8"))
        XCTAssertEqual(vSUT.state.candidates.map(\.pid), [0x2001])
        XCTAssertEqual(try snapshotRepo.candidates(for: Self.accountA, vehicleID: Self.vehicleB).map(\.pid), [0x2001])
    }

    /// `PIDExplorerState` の由来バッジ・エラー変換キー・数式ドラフト検証分岐を直接網羅します。
    /// 責務: モデル経路で到達しにくい全エラーケースと `OriginBadgeKind` 変換を検証します。
    func testStateErrorMappingOriginBadgesAndDraftValidationEdges() throws {
        XCTAssertEqual(PIDExplorerState.OriginBadgeKind(originKind: .officialAdmin).localizationKey, "pid_explorer.origin.official_admin")
        XCTAssertEqual(PIDExplorerState.OriginBadgeKind(originKind: .communityApproved).localizationKey, "pid_explorer.origin.community_approved")
        XCTAssertEqual(PIDExplorerState.OriginBadgeKind(originKind: .localCustom).localizationKey, "pid_explorer.origin.local_custom")

        let cases: [(any Error, String)] = [
            (ManageCustomOBDPIDUseCase.Error.emptyAccountIdentifier, "pid_explorer.error.account_required"),
            (SubmitCommunityPIDUseCase.Error.customDefinitionNotFound, "pid_explorer.error.custom_pid_not_found"),
            (SubmitCommunityPIDUseCase.Error.licenseAttestationRequired, "pid_explorer.submission.error.license_required"),
            (SubmitCommunityPIDUseCase.Error.dailySubmissionQuotaExceeded(limit: 10), "pid_explorer.submission.error.daily_quota_exceeded"),
            (SubmitPIDReliabilityReportUseCase.Error.invalidVehicleModelCode, "pid_explorer.report.error.invalid_vehicle_model"),
            (SubmitPIDReliabilityReportUseCase.Error.invalidObservedSampleCount, "pid_explorer.report.error.invalid_sample_count"),
            (SubmitPIDReliabilityReportUseCase.Error.dailyTotalReportQuotaExceeded(limit: 20), "pid_explorer.report.error.daily_total_quota_exceeded"),
            (
                SubmitPIDReliabilityReportUseCase.Error.dailyDefinitionReportQuotaExceeded(definitionKey: "k", limit: 3),
                "pid_explorer.report.error.daily_definition_quota_exceeded"
            ),
            (NSError(domain: "t", code: 1), "fallback.key")
        ]
        for (err, expected) in cases { XCTAssertEqual(PIDExplorerState.errorKey(for: err, fallback: "fallback.key"), expected) }

        var draft = PIDExplorerState.FormulaDraft(pidText: "1029", headerText: "ZZZ")
        XCTAssertEqual(draft.makeDraftInput(), .failure("pid_explorer.error.invalid_header_format"))
        draft.headerText = "7B0"; draft.minimumValueText = "nan_text"
        XCTAssertEqual(draft.makeDraftInput(), .failure("pid_explorer.error.invalid_value_range"))
        draft.minimumValueText = "0"; draft.sampleHexText = "A"
        XCTAssertEqual(draft.makeDraftInput(), .failure("pid_explorer.formula.error.odd_hex_digits"))
    }

    private func makeSUT(
        ports: PIDExplorerPortsFake? = nil, customRepo: (any CustomOBDPIDDefinitionRepository)? = nil,
        snapshotRepo: (any PIDDiscoverySnapshotRepository)? = nil, includeSessionHexPort: Bool = true,
        canStartDiscovery: @escaping @MainActor () -> Bool = { true },
        requestAdapterOccupancy: @escaping @MainActor (UInt64) -> Bool = { _ in true },
        releaseAdapterOccupancy: @escaping @MainActor (UInt64) -> Void = { _ in }
    ) throws -> PIDExplorerModel {
        let resolvedPorts = ports ?? PIDExplorerPortsFake(); let queue = try DatabaseQueue()
        let resolvedCustom = try customRepo ?? GRDBCustomOBDPIDDefinitionRepository(databaseQueue: queue)
        let resolvedSnapshot = try snapshotRepo ?? GRDBPIDDiscoverySnapshotRepository(databaseQueue: queue)
        let cacheRepo = try GRDBCommunityPIDCacheRepository(databaseQueue: queue)
        let sha256: @Sendable (String) -> String = { SHA256.hash(data: Data($0.utf8)).map { String(format: "%02x", $0) }.joined() }
        return PIDExplorerModel(
            liveDiscovery: RunPIDLiveDiscoveryUseCase(samplingPort: resolvedPorts, snapshotRepository: resolvedSnapshot),
            manageCustomPID: ManageCustomOBDPIDUseCase(repository: resolvedCustom),
            submitCommunityPID: SubmitCommunityPIDUseCase(
                customPIDRepository: resolvedCustom, cacheRepository: cacheRepo,
                reporterFingerprint: CommunityPIDReporterFingerprint.value(for:), sha256Hex: sha256
            ),
            submitReliabilityReport: SubmitPIDReliabilityReportUseCase(
                cacheRepository: cacheRepo, reporterFingerprint: CommunityPIDReporterFingerprint.value(for:), sha256Hex: sha256
            ),
            synchronizeCommunityPID: SynchronizeCommunityPIDUseCase(
                remotePort: resolvedPorts, cacheRepository: cacheRepo, customPIDRepository: resolvedCustom, sha256Hex: sha256
            ),
            sessionHexPort: includeSessionHexPort ? resolvedPorts : nil, localeProvider: { Locale(identifier: "en_US") },
            canStartDiscovery: canStartDiscovery, requestAdapterOccupancy: requestAdapterOccupancy, releaseAdapterOccupancy: releaseAdapterOccupancy
        )
    }
}

/// 探索・過去ログHex抽出・コミュニティ遠隔同期の3ポートを単一クラスで模擬するテストダブルです。
@MainActor
private final class PIDExplorerPortsFake:
    PIDDiscoverySamplingPort, PIDDiscoverySessionHexPort, CommunityPIDSubmissionRemotePort, @unchecked Sendable {
    var sampleHandler: @Sendable (PIDDiscoverySamplingPlan, OBDConnectionEndpoint) async throws -> [PIDDiscoverySamplingObservation] = { _, _ in [] }
    var endSessionHandler: @Sendable () async -> Void = {}; var endSessionCount = 0
    var hexHandler: @Sendable (ConnectionSessionID, String, String?) async throws -> [PIDDiscoverySessionRawHexEntry] = { _, _, _ in [] }
    var fetchSubmissionsHandler: @Sendable (String) async throws -> [CommunityPIDSubmission] = { _ in [] }
    var fetchReportsHandler: @Sendable (String, String, Date, Date, Int) async throws -> [CommunityPIDReliabilityReport] = { _, _, _, _, _ in [] }

    func sample(_ plan: PIDDiscoverySamplingPlan, using endpoint: OBDConnectionEndpoint) async throws -> [PIDDiscoverySamplingObservation] {
        try await sampleHandler(plan, endpoint)
    }
    func endSession() async { endSessionCount += 1; await endSessionHandler() }
    func extractExperimentalRawHex(
        sessionID: ConnectionSessionID, accountIdentifier: String, vehicleModelCode: String?
    ) async throws -> [PIDDiscoverySessionRawHexEntry] { try await hexHandler(sessionID, accountIdentifier, vehicleModelCode) }
    func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission { submission }
    func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission? { nil }
    func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission] { try await fetchSubmissionsHandler(vehicleModelCode) }
    func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws {}
    func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport? { nil }
    func fetchReliabilityReports(
        definitionKey: String, reportedFormulaDigest: String, since earliestDate: Date, until latestDate: Date, limit: Int
    ) async throws -> [CommunityPIDReliabilityReport] { try await fetchReportsHandler(definitionKey, reportedFormulaDigest, earliestDate, latestDate, limit) }
}
