import Foundation
import ZD8Domain

/// 独自PID探索・ログHex数式ラボ・コミュニティ共有画面の全体状態です。
struct PIDExplorerState: Equatable, Sendable {
    /// 探索画面の作業モードです。
    enum Mode: String, Equatable, Hashable, CaseIterable, Sendable {
        case liveDiscovery
        case sessionHexLab
    }

    /// データ元3種（公式・コミュニティ承認済み・端末独自）を表すバッジ区分です。
    enum OriginBadgeKind: String, Equatable, Hashable, CaseIterable, Sendable {
        case officialAdmin
        case communityApproved
        case localCustom

        /// ドメインの `OBDPIDOriginKind` からバッジ区分を生成します。
        ///
        /// 責務: 定義由来を3種の表示バッジ種別へ変換します。
        init(originKind: OBDPIDOriginKind) {
            switch originKind {
            case .officialAdmin: self = .officialAdmin
            case .communityApproved: self = .communityApproved
            case .localCustom: self = .localCustom
            }
        }

        /// データ元バッジ表示用のローカライズキーです。
        var localizationKey: String {
            switch self {
            case .officialAdmin: "pid_explorer.origin.official_admin"
            case .communityApproved: "pid_explorer.origin.community_approved"
            case .localCustom: "pid_explorer.origin.local_custom"
            }
        }
    }

    /// データ元3種の表示件数サマリーです。
    struct DataOriginSummary: Equatable, Sendable {
        let officialAdminCount: Int
        let communityApprovedCount: Int
        let localCustomCount: Int
        var totalCount: Int { officialAdminCount + communityApprovedCount + localCustomCount }
    }

    /// 公式・コミュニティ承認済み・端末独自を重複優先解決したカタログ表示1件分です。
    struct CatalogEntryItem: Identifiable, Equatable, Sendable {
        var id: String { definition.definitionKey }
        let definition: OBDPIDDefinition
        let customDefinition: CustomOBDPIDDefinition?
        let originBadge: OriginBadgeKind
        let isExperimental: Bool
        let isPromotedLocalDuplicate: Bool
        let supersededLocalDefinitions: [CustomOBDPIDDefinition]
        let reliabilityScore: PIDReliabilityScore?

        var displayTitle: String? { customDefinition?.displayName }
        var communitySubmissionStatus: CommunitySubmissionStatus? { customDefinition?.communitySubmissionStatus }
        var formattedCode: String { definition.request.formattedCode }

        /// 重複解決済みカタログ結果と任意スコアから表示項目を構築します。
        ///
        /// 責務: 由来バッジ・実験的フラグ・並存ローカル情報・信頼性スコアを1件の表示モデルへまとめます。
        init(
            resolved: SynchronizeCommunityPIDUseCase.ResolvedPIDCatalogEntry,
            reliabilityScore: PIDReliabilityScore? = nil
        ) {
            self.definition = resolved.definition
            self.customDefinition = resolved.customDefinition
            self.originBadge = OriginBadgeKind(originKind: resolved.definition.originKind)
            self.isExperimental = resolved.definition.verificationStatus == .experimental
            self.isPromotedLocalDuplicate = resolved.isPromotedLocalDuplicate
            self.supersededLocalDefinitions = resolved.supersededLocalDefinitions
            self.reliabilityScore = reliabilityScore
        }
    }

    /// 独自PID作成・数式プレビュー用の編集ドラフトです（`isDirty` により自動保護されます）。
    struct FormulaDraft: Equatable, Sendable {
        var editingCustomID: UUID? = nil; var vehicleID: VehicleID? = nil
        var service: UInt8 = 0x22; var pidText = ""; var headerText = ""; var responseHeaderText = ""
        var vehicleModelCode = ""; var canonicalMetricKey: String? = nil; var category: OBDPIDCategory? = nil
        var transmissionType: OBDPIDTransmissionFilter = .any; var displayName = ""; var notes = ""
        var requiredByteCount = 1; var formula = "A"; var unit = ""
        var minimumValueText = ""; var maximumValueText = ""; var pollingTier: OBDPIDPollingTier = .normal
        var sourceURI = ""; var sampleHexText = ""
        var isDraft = true; var isDirty = false; var lastSavedAt: Date? = nil

        /// 入力検証エラーのローカライズキーを表す型付きエラーです。
        struct ValidationMessageKey: Error, Equatable, Sendable, ExpressibleByStringLiteral {
            let rawValue: String
            init(_ rawValue: String) { self.rawValue = rawValue }
            init(stringLiteral value: String) { self.rawValue = value }
        }
    }

    /// コミュニティ投稿確認シートの状態です。
    struct SubmissionSheetState: Equatable, Sendable {
        var isPresented = false; var targetCustomPIDID: UUID? = nil
        var displayName = ""; var notes = ""; var sourceURI = ""; var sampleHexText = ""
        var canonicalMetricKey: String? = nil; var category: OBDPIDCategory? = nil
        var hasAcceptedLicenseAttestation = false; var isSubmitting = false; var inlineErrorKey: String? = nil
    }

    /// 実車観測に基づく信頼性報告シートの状態です。
    struct ReliabilityReportSheetState: Equatable, Sendable {
        var isPresented = false; var targetDefinition: OBDPIDDefinition? = nil
        var outcome: PIDReliabilityReportOutcome = .successValid
        var hasReferenceMeterVerification = false; var observedSampleCount = 1
        var isSubmitting = false; var inlineErrorKey: String? = nil
    }

    var accountIdentifier: String? = nil
    var selectedVehicleID: VehicleID? = nil
    var selectedVehicleModelCode: String? = nil
    var selectedEndpoint: OBDConnectionEndpoint? = nil
    var mode: Mode = .liveDiscovery
    var isDiscoveryActive = false
    var isSnapshotLoading = false
    var changedOnlyFilter = true
    var candidates: [PIDDiscoveryCandidate] = []
    var selectedSamplingTargets: [PIDDiscoverySamplingTarget] = []
    var selectedSessionID: ConnectionSessionID? = nil
    var isExtractingSessionHex = false
    var sessionHexEntries: [PIDDiscoverySessionRawHexEntry] = []
    var customDefinitions: [CustomOBDPIDDefinition] = []
    var publicDefinitions: [OBDPIDDefinition] = []
    var communitySubmissions: [CommunityPIDSubmission] = []
    var reliabilityScoresByDefinitionKey: [String: PIDReliabilityScore] = [:]
    var catalogEntries: [CatalogEntryItem] = []
    var formulaDraft = FormulaDraft()
    var formulaPreview: PIDFormulaEditorPresentation.PreviewResult = .empty
    var submissionSheet = SubmissionSheetState()
    var reliabilityReportSheet = ReliabilityReportSheetState()
    var isSavingCustomPID = false
    var isSyncingCommunity = false
    var lastCommunitySyncAt: Date? = nil
    var inlineErrorKey: String? = nil
    var inlineNoticeKey: String? = nil
    var discoveryStopNoticeKey: String? = nil

    var hasUnsavedDraft: Bool { formulaDraft.isDirty }
    var experimentalWarningBannerKey: String { "pid_explorer.banner.experimental_isolation" }
    var nonEmptyAccountIdentifier: String? { Self.normalizedAccountIdentifier(accountIdentifier) }
    var filteredCandidates: [PIDDiscoveryCandidate] { changedOnlyFilter ? candidates.filter(\.hasChangedValues) : candidates }
    var filteredSessionHexEntries: [PIDDiscoverySessionRawHexEntry] {
        changedOnlyFilter ? sessionHexEntries.filter { $0.distinctValueCount > 1 } : sessionHexEntries
    }
    var canAddMoreSamplingTargets: Bool {
        selectedSamplingTargets.count < PIDDiscoveryObservationPolicy.maxConcurrentSelections
    }

    var dataOriginSummary: DataOriginSummary {
        var official = 0; var community = 0; var local = 0
        for entry in catalogEntries {
            switch entry.originBadge {
            case .officialAdmin: official += 1
            case .communityApproved: community += 1
            case .localCustom: local += 1
            }
        }
        return DataOriginSummary(officialAdminCount: official, communityApprovedCount: community, localCustomCount: local)
    }

    /// 選択サンプリング対象を追加または解除し、16件上限超過時はエラーキーを返します。
    ///
    /// 責務: 選択トグルと同時選択上限（16件）ガードを副作用なく適用します。
    mutating func toggleSamplingTarget(_ target: PIDDiscoverySamplingTarget) -> String? {
        if let existingIndex = selectedSamplingTargets.firstIndex(where: { $0.request == target.request }) {
            selectedSamplingTargets.remove(at: existingIndex)
            return nil
        }
        guard canAddMoreSamplingTargets else { return "pid_explorer.error.selection_limit_exceeded" }
        selectedSamplingTargets.append(target)
        return nil
    }

    /// 編集ドラフトを更新し、数式プレビューを即時再計算します。
    ///
    /// 責務: フォーム入力変更を反映し、未保存保護フラグと最新プレビュー結果を一貫更新します。
    mutating func applyDraft(_ draft: FormulaDraft, locale: Locale = .autoupdatingCurrent) {
        formulaDraft = draft
        formulaPreview = formulaDraft.evaluatePreview(locale: locale)
    }

    /// 表示モード・フィルタ・サンプリング選択の純粋状態更新アクションを適用します。
    ///
    /// 責務: 副作用を伴わないUI設定・選択更新を一箇所で処理します。
    mutating func applyViewOrSelectionAction(_ action: PIDExplorerAction) {
        switch action {
        case let .endpointChanged(endpoint): selectedEndpoint = endpoint
        case let .modeChanged(mode): self.mode = mode
        case let .changedOnlyFilterChanged(enabled): changedOnlyFilter = enabled
        case .clearInlineMessages: inlineErrorKey = nil; inlineNoticeKey = nil; discoveryStopNoticeKey = nil
        case let .toggleSamplingTarget(target): inlineErrorKey = toggleSamplingTarget(target)
        case let .removeSamplingTarget(request): selectedSamplingTargets.removeAll { $0.request == request }
        case .clearSamplingTargets: selectedSamplingTargets = []
        default: break
        }
    }

    /// 数式エディタへのプレフィル・更新・破棄アクションを適用します。
    ///
    /// 責務: 探索候補・過去ログHex・既存定義からのドラフト構築と即時プレビュー更新を行います。
    mutating func applyDraftAction(_ action: PIDExplorerAction, locale: Locale) {
        switch action {
        case let .applySessionHexEntryToEditor(entry):
            applyDraft(.fromPrefill(
                service: entry.service, pid: entry.pid, header: entry.header,
                responseHeader: entry.responseHeader, rawBytes: entry.latestHexPayload,
                vehicleID: selectedVehicleID, modelCode: selectedVehicleModelCode
            ), locale: locale)
        case let .applyCandidateToEditor(candidate):
            applyDraft(.fromPrefill(
                service: candidate.service, pid: candidate.pid, header: candidate.header,
                responseHeader: candidate.responseHeader, rawBytes: candidate.latestHexPayload,
                vehicleID: selectedVehicleID, modelCode: selectedVehicleModelCode
            ), locale: locale)
        case let .applyExternalHexToEditor(service, pid, header, responseHeader, rawBytes):
            applyDraft(.fromPrefill(
                service: service, pid: pid, header: header,
                responseHeader: responseHeader, rawBytes: rawBytes,
                vehicleID: selectedVehicleID, modelCode: selectedVehicleModelCode
            ), locale: locale)
        case .beginNewDraft, .discardDraft:
            applyDraft(FormulaDraft(vehicleID: selectedVehicleID, vehicleModelCode: selectedVehicleModelCode ?? ""), locale: locale)
        case let .editCustomDefinition(custom):
            applyDraft(.fromCustomDefinition(custom), locale: locale)
        case let .updateDraft(draft):
            applyDraft(draft, locale: locale)
        default: break
        }
    }

    /// 連続探索の終了理由をUI通知キーおよびインラインエラーへ反映します。
    ///
    /// 責務: キャンセル時はエラー化せず、タイムアウト・通信切断・拒否時は明示エラーとして残します。
    @MainActor
    mutating func applyDiscoveryStopReason(_ reason: RunPIDLiveDiscoveryUseCase.StopReason) {
        switch reason {
        case .cancelled: discoveryStopNoticeKey = nil
        case .timedOut:
            discoveryStopNoticeKey = "pid_explorer.discovery.stopped.timed_out"
            inlineErrorKey = "pid_explorer.discovery.stopped.timed_out"
        case .transportFailure:
            discoveryStopNoticeKey = "pid_explorer.discovery.stopped.transport_failure"
            inlineErrorKey = "pid_explorer.discovery.stopped.transport_failure"
        case .adapterRejected:
            discoveryStopNoticeKey = "pid_explorer.discovery.stopped.adapter_rejected"
            inlineErrorKey = "pid_explorer.discovery.stopped.adapter_rejected"
        case .failed:
            discoveryStopNoticeKey = "pid_explorer.discovery.stopped.failed"
            inlineErrorKey = "pid_explorer.discovery.stopped.failed"
        }
    }

    /// 重複優先順位解決済みのカタログエントリと信頼性スコアを統合して更新します。
    ///
    /// 責務: データ元3種・実験フラグ・並存ローカル情報・信頼性スコアを一覧モデルへ再構築します。
    @MainActor
    mutating func rebuildCatalog(using synchronizeUseCase: SynchronizeCommunityPIDUseCase?) {
        let resolved: [SynchronizeCommunityPIDUseCase.ResolvedPIDCatalogEntry] =
            if let synchronizeUseCase {
                synchronizeUseCase.resolveEffectiveDefinitions(
                    publicDefinitions: publicDefinitions,
                    localCustomDefinitions: customDefinitions,
                    forVehicleModelCode: selectedVehicleModelCode
                )
            } else {
                customDefinitions.filter { !$0.isDeleted }.map {
                    SynchronizeCommunityPIDUseCase.ResolvedPIDCatalogEntry(
                        definition: $0.definition, customDefinition: $0,
                        isPromotedLocalDuplicate: false, supersededLocalDefinitions: []
                    )
                }
            }
        catalogEntries = resolved.map {
            CatalogEntryItem(resolved: $0, reliabilityScore: reliabilityScoresByDefinitionKey[$0.definition.definitionKey])
        }
    }

    /// アカウント切替・ログアウト時にアカウント依存状態をすべて初期化します。
    ///
    /// 責務: 前アカウントの独自PID・候補・キャッシュ・ドラフト・エラーの残留を完全に遮断します。
    mutating func resetForAccountChange(newAccount: String?) {
        accountIdentifier = newAccount
        isDiscoveryActive = false; isSnapshotLoading = false; isExtractingSessionHex = false
        isSavingCustomPID = false; isSyncingCommunity = false
        candidates = []; selectedSamplingTargets = []; selectedSessionID = nil
        sessionHexEntries = []; customDefinitions = []; communitySubmissions = []
        reliabilityScoresByDefinitionKey = [:]; catalogEntries = []
        formulaDraft = FormulaDraft(vehicleID: selectedVehicleID, vehicleModelCode: selectedVehicleModelCode ?? "")
        formulaPreview = .empty
        submissionSheet = SubmissionSheetState(); reliabilityReportSheet = ReliabilityReportSheetState()
        lastCommunitySyncAt = nil; inlineErrorKey = nil; inlineNoticeKey = nil; discoveryStopNoticeKey = nil
    }

    /// 投稿・信頼性報告シートの開閉および入力変更アクションを反映します（対象不在時はエラーキーを返却）。
    ///
    /// 責務: シートUI状態の遷移を純粋状態側へ集約し、入力値とエラー表示を整合管理します。
    mutating func applySheetAction(_ action: PIDExplorerAction) -> String? {
        switch action {
        case let .presentSubmissionSheet(customPIDID):
            guard let target = customDefinitions.first(where: { $0.id == customPIDID }) else {
                return "pid_explorer.error.custom_pid_not_found"
            }
            let initialURI = target.definition.sourceURI == CustomOBDPIDDefinition.defaultLocalSourceURI ? "" : target.definition.sourceURI
            submissionSheet = SubmissionSheetState(
                isPresented: true, targetCustomPIDID: target.id,
                displayName: target.displayName, notes: target.notes, sourceURI: initialURI,
                sampleHexText: PIDFormulaEditorPresentation.formatHexString(from: target.sampleHexPayload),
                canonicalMetricKey: target.definition.canonicalMetricKey, category: target.definition.category
            )
        case .dismissSubmissionSheet:
            submissionSheet.isPresented = false; submissionSheet.inlineErrorKey = nil
        case let .updateSubmissionSheet(displayName, notes, sourceURI, sampleHexText, canonicalMetricKey, category, accepted):
            submissionSheet.displayName = displayName; submissionSheet.notes = notes
            submissionSheet.sourceURI = sourceURI; submissionSheet.sampleHexText = sampleHexText
            submissionSheet.canonicalMetricKey = canonicalMetricKey; submissionSheet.category = category
            submissionSheet.hasAcceptedLicenseAttestation = accepted
        case let .presentReliabilityReportSheet(definition):
            reliabilityReportSheet = ReliabilityReportSheetState(isPresented: true, targetDefinition: definition)
        case .dismissReliabilityReportSheet:
            reliabilityReportSheet.isPresented = false; reliabilityReportSheet.inlineErrorKey = nil
        case let .updateReliabilityReportSheet(outcome, hasReference, sampleCount):
            reliabilityReportSheet.outcome = outcome
            reliabilityReportSheet.hasReferenceMeterVerification = hasReference
            reliabilityReportSheet.observedSampleCount = max(0, sampleCount)
        default: break
        }
        return nil
    }
}
