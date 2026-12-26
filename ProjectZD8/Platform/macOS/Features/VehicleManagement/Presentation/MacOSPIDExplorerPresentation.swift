#if os(macOS)
import Foundation
import ZD8Domain

/// macOS 版独自 PID 探索・数式ラボ（Screen #28 `NavigationSplitView` 2 ペイン）およびコミュニティ共有（#29 2 カラムシート）の純粋プレゼンテーション定義です。
enum MacOSPIDExplorerPresentation {
    /// macOS システムカラーにマッピングするための意味的トーン種別です。
    enum SemanticTone: String, Equatable, Hashable, Sendable {
        case accentCyan, warningOrange, healthyGreen, criticalRed, neutral
    }

    /// `NavigationSplitView` 左ペインの行選択対象を表す識別子です。
    enum SidebarSelection: Equatable, Hashable, Sendable {
        case candidate(String), sessionHex(String), catalogEntry(String), newDraft
    }

    /// データ元 3 種（管理者公式・コミュニティ承認済み・端末独自）の表示バッジ仕様です。
    struct OriginBadge: Equatable, Identifiable, Sendable {
        let id: PIDExplorerState.OriginBadgeKind
        let titleKey: String
        let shortLabelKey: String
        let symbolName: String
        let tone: SemanticTone
        let count: Int
    }

    /// 画面上部へ常時配置する `experimental` オレンジ警告バナー仕様です。
    struct ExperimentalWarningBanner: Equatable, Sendable {
        let badgeKey: String
        let titleKey: String
        let messageKey: String
        let tone: SemanticTone
        let symbolName: String
    }

    /// 画面およびシート内のインラインバナー表示種別です。
    enum InlineBanner: Equatable, Sendable {
        case error(String), warning(String), notice(String)

        /// 表示本文のローカライズキーです。
        var messageKey: String {
            switch self {
            case let .error(key), let .warning(key), let .notice(key): return key
            }
        }

        /// バナー種別に応じた意味的配色トーンです。
        var tone: SemanticTone {
            switch self {
            case .error: .criticalRed
            case .warning: .warningOrange
            case .notice: .accentCyan
            }
        }

        /// バナー左端に配置する SF Symbol 名です。
        var symbolName: String {
            switch self {
            case .error: "xmark.octagon.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .notice: "checkmark.circle.fill"
            }
        }
    }

    /// 左ペインで選択された行を右ペインヘッダーやインスペクタへ表示するための要約モデルです。
    struct SelectedRowPresentation: Equatable, Sendable {
        let selection: SidebarSelection
        let formattedCode: String
        let titleText: String?
        let titleFallbackKey: String
        let originBadge: OriginBadge?
        let isExperimental: Bool
        let experimentalBadgeKey: String
        let sampleCount: Int?
        let distinctValueCount: Int?
        let latestHexText: String?
        let statusKey: String?
    }

    /// 統合ツールバーに配置する 1 ボタン分の表示仕様です。
    struct ToolbarItemContent: Equatable, Identifiable, Sendable {
        /// ツールバーボタン操作の種別です。
        enum Action: Equatable, Sendable {
            case toggleDiscovery(isActive: Bool), resetObservations, refreshCommunity, beginNewDraft, submitSelectedCustomPID(UUID)
        }

        var id: String { accessibilityIdentifier }
        let titleKey: String
        let helpKey: String
        let symbolName: String
        let isProminent: Bool
        let isEnabled: Bool
        let accessibilityIdentifier: String
        let action: Action
    }

    /// macOS Screen #28 ウィンドウ上部ツールバーの表示項目と有効状態です。
    struct ToolbarState: Equatable, Sendable {
        /// ライブ探索の開始／停止ボタン仕様です。
        let discoveryItem: ToolbarItemContent
        /// 観測リセットボタン仕様です。
        let resetItem: ToolbarItemContent
        /// コミュニティ同期ボタン仕様です。
        let syncItem: ToolbarItemContent
        /// 新規ドラフト作成ボタン仕様です。
        let newDraftItem: ToolbarItemContent
        /// 選択中独自 PID のコミュニティ投稿ボタン仕様です（対象外時は `nil`）。
        let submitItem: ToolbarItemContent?

        /// ツールバーへ並べる全項目を固定順で返します。
        var allItems: [ToolbarItemContent] {
            var items = [discoveryItem, resetItem, syncItem, newDraftItem]
            if let submitItem { items.append(submitItem) }
            return items
        }

        /// 現在の探索状態と選択中カタログ項目からツールバー表示仕様を算出します。
        ///
        /// 責務: 接続・選択対象・探索中・同期中の各条件に基づきボタン有効状態と操作種別を構築します。
        init(state: PIDExplorerState, selectedCatalogEntry: PIDExplorerState.CatalogEntryItem? = nil) {
            let canStart = state.selectedVehicleID != nil && state.selectedEndpoint != nil && !state.selectedSamplingTargets.isEmpty
            if state.isDiscoveryActive {
                self.discoveryItem = ToolbarItemContent(
                    titleKey: "pid_explorer.toolbar.stop_discovery", helpKey: "pid_explorer.toolbar.stop_discovery_help",
                    symbolName: "stop.fill", isProminent: true, isEnabled: true,
                    accessibilityIdentifier: "macos-pid-explorer-toolbar-discovery", action: .toggleDiscovery(isActive: true)
                )
            } else {
                self.discoveryItem = ToolbarItemContent(
                    titleKey: "pid_explorer.toolbar.start_discovery", helpKey: "pid_explorer.toolbar.start_discovery_help",
                    symbolName: "play.fill", isProminent: true, isEnabled: canStart,
                    accessibilityIdentifier: "macos-pid-explorer-toolbar-discovery", action: .toggleDiscovery(isActive: false)
                )
            }
            self.resetItem = ToolbarItemContent(
                titleKey: "pid_explorer.toolbar.reset", helpKey: "pid_explorer.toolbar.reset_help",
                symbolName: "arrow.counterclockwise", isProminent: false,
                isEnabled: !state.isDiscoveryActive && !state.candidates.isEmpty,
                accessibilityIdentifier: "macos-pid-explorer-toolbar-reset", action: .resetObservations
            )
            self.syncItem = ToolbarItemContent(
                titleKey: "pid_explorer.toolbar.sync", helpKey: "pid_explorer.toolbar.sync_help",
                symbolName: "arrow.triangle.2.circlepath", isProminent: false,
                isEnabled: !state.isSyncingCommunity && state.nonEmptyAccountIdentifier != nil,
                accessibilityIdentifier: "macos-pid-explorer-toolbar-sync", action: .refreshCommunity
            )
            self.newDraftItem = ToolbarItemContent(
                titleKey: "pid_explorer.toolbar.new_draft", helpKey: "pid_explorer.toolbar.new_draft_help",
                symbolName: "plus", isProminent: false, isEnabled: true,
                accessibilityIdentifier: "macos-pid-explorer-toolbar-new-draft", action: .beginNewDraft
            )
            self.submitItem = Self.makeSubmitItem(state: state, selectedCatalogEntry: selectedCatalogEntry)
        }

        /// 選択中カタログ項目が確定済み端末独自 PID の場合のみ投稿ボタン仕様を生成します。
        ///
        /// 責務: 下書き以外の独自定義に対してコミュニティ投稿導線と有効状態を構築します。
        private static func makeSubmitItem(
            state: PIDExplorerState,
            selectedCatalogEntry: PIDExplorerState.CatalogEntryItem?
        ) -> ToolbarItemContent? {
            guard let custom = selectedCatalogEntry?.customDefinition, !custom.isDraft else { return nil }
            return ToolbarItemContent(
                titleKey: "pid_explorer.toolbar.submit_community", helpKey: "pid_explorer.toolbar.submit_community_help",
                symbolName: "arrow.up.doc", isProminent: false,
                isEnabled: state.nonEmptyAccountIdentifier != nil && !state.submissionSheet.isSubmitting,
                accessibilityIdentifier: "macos-pid-explorer-toolbar-submit", action: .submitSelectedCustomPID(custom.id)
            )
        }
    }

    /// Screen #29（コミュニティ投稿 2 カラムシート）用の見出し・フィールド・同意・匿名注記キー群です。
    struct SubmissionSheetLabels: Equatable, Sendable {
        let sheetTitleKey = "pid_explorer.submission.title"
        let leftColumnTitleKey = "pid_explorer.submission.column.definition_preview"
        let rightColumnTitleKey = "pid_explorer.submission.column.metadata_form"
        let definitionSummaryLabelKey = "pid_explorer.submission.field.definition_summary"
        let sampleHexLabelKey = "pid_explorer.submission.field.sample_hex"
        let displayNameLabelKey = "pid_explorer.submission.field.display_name"
        let notesLabelKey = "pid_explorer.submission.field.notes"
        let sourceURILabelKey = "pid_explorer.submission.field.source_uri"
        let categoryLabelKey = "pid_explorer.submission.field.category"
        /// 外部 DB（`OBDb` 等）転載禁止の必須同意チェックラベルキーです。
        let licenseAttestationLabelKey = "pid_explorer.submission.license_attestation"
        let licenseAttestationDetailKey = "pid_explorer.submission.license_attestation_detail"
        /// アカウント削除時の匿名公開技術データ維持・個人紐付け消去注記キーです。
        let anonymityRetentionNoteKey = "pid_explorer.submission.anonymity_retention_note"
        let submitButtonKey = "pid_explorer.submission.submit"
        let cancelButtonKey = "pid_explorer.common.cancel"
        let canSubmit: Bool
    }

    /// Screen #29（信頼性報告 2 カラムシート）用の見出し・フィールド・匿名注記キー群です。
    struct ReliabilitySheetLabels: Equatable, Sendable {
        let sheetTitleKey = "pid_explorer.report.title"
        let leftColumnTitleKey = "pid_explorer.report.column.target_definition"
        let rightColumnTitleKey = "pid_explorer.report.column.observation_form"
        let outcomeLabelKey = "pid_explorer.report.field.outcome"
        let sampleCountLabelKey = "pid_explorer.report.field.sample_count"
        let referenceMeterLabelKey = "pid_explorer.report.reference_meter_verification"
        /// アカウント削除時の匿名技術データ維持・個人紐付け消去注記キーです。
        let anonymityRetentionNoteKey = "pid_explorer.report.anonymity_retention_note"
        let submitButtonKey = "pid_explorer.report.submit"
        let cancelButtonKey = "pid_explorer.common.cancel"
        let canSubmit: Bool
    }

    /// データ元 3 種のサマリーから一覧表示用のバッジ配列を構築します。
    ///
    /// 責務: 管理者公式・コミュニティ承認済み・端末独自の固定順で件数付きバッジ仕様を返します。
    static func originBadges(from summary: PIDExplorerState.DataOriginSummary) -> [OriginBadge] {
        [
            originBadge(for: .officialAdmin, count: summary.officialAdminCount),
            originBadge(for: .communityApproved, count: summary.communityApprovedCount),
            originBadge(for: .localCustom, count: summary.localCustomCount)
        ]
    }

    /// データ元区分から 1 件分のバッジ表示仕様を生成します。
    ///
    /// 責務: 3 種のデータ元に対応するローカライズキー・短縮キー・SF Symbol・配色トーンを解決します。
    static func originBadge(for kind: PIDExplorerState.OriginBadgeKind, count: Int = 0) -> OriginBadge {
        switch kind {
        case .officialAdmin:
            return OriginBadge(
                id: kind, titleKey: kind.localizationKey, shortLabelKey: "pid_explorer.origin.short.official_admin",
                symbolName: "checkmark.seal.fill", tone: .accentCyan, count: count
            )
        case .communityApproved:
            return OriginBadge(
                id: kind, titleKey: kind.localizationKey, shortLabelKey: "pid_explorer.origin.short.community_approved",
                symbolName: "person.2.badge.gearshape.fill", tone: .healthyGreen, count: count
            )
        case .localCustom:
            return OriginBadge(
                id: kind, titleKey: kind.localizationKey, shortLabelKey: "pid_explorer.origin.short.local_custom",
                symbolName: "wrench.and.screwdriver.fill", tone: .neutral, count: count
            )
        }
    }

    /// 画面上部に常時表示する `experimental` オレンジ警告バナー仕様を返します。
    ///
    /// 責務: `PIDExplorerState` が提供する隔離警告キーとオレンジ警告表現を統合します。
    static func experimentalWarningBanner(for state: PIDExplorerState) -> ExperimentalWarningBanner {
        ExperimentalWarningBanner(
            badgeKey: "pid_explorer.badge.experimental",
            titleKey: "pid_explorer.banner.experimental_title",
            messageKey: state.experimentalWarningBannerKey,
            tone: .warningOrange,
            symbolName: "exclamationmark.triangle.fill"
        )
    }

    /// `NavigationSplitView` 左ペインの現在選択を最新の一覧候補へ同期・正規化します。
    ///
    /// 責務: 選択中の行が有効なら維持し、無効時は現在モードの先頭候補・カタログ・未保存ドラフトへフォールバックします。
    static func resolvedSelection(current: SidebarSelection?, in state: PIDExplorerState) -> SidebarSelection? {
        if let current, isSelectionValid(current, in: state) { return current }
        if state.mode == .liveDiscovery, let firstCandidate = state.filteredCandidates.first {
            return .candidate(firstCandidate.id)
        }
        if state.mode == .sessionHexLab, let firstHex = state.filteredSessionHexEntries.first {
            return .sessionHex(firstHex.id)
        }
        if let firstCatalog = state.catalogEntries.first {
            return .catalogEntry(firstCatalog.id)
        }
        return state.hasUnsavedDraft ? .newDraft : nil
    }

    /// 指定された左ペイン選択行に対する詳細表示用プレゼンテーションを構築します。
    ///
    /// 責務: 選択種別に応じて探索候補・過去 Hex またはカタログ・ドラフトの要約モデルを生成します。
    static func selectedRowPresentation(
        for selection: SidebarSelection?,
        in state: PIDExplorerState
    ) -> SelectedRowPresentation? {
        guard let selection else { return nil }
        switch selection {
        case .candidate, .sessionHex:
            return liveOrHexRowPresentation(for: selection, in: state)
        case .catalogEntry, .newDraft:
            return catalogOrDraftRowPresentation(for: selection, in: state)
        }
    }

    /// メイン画面内に表示する最優先のインラインバナーを解決します。
    ///
    /// 責務: エラー・停止警告・完了通知を優先順で 1 件のインラインバナーへ整形します。
    static func mainInlineBanner(for state: PIDExplorerState) -> InlineBanner? {
        inlineBanner(errorKey: state.inlineErrorKey, stopNoticeKey: state.discoveryStopNoticeKey, noticeKey: state.inlineNoticeKey)
    }

    /// 数式プレビュー結果から右ペイン数式エディタ内のインラインバナーを解決します。
    ///
    /// 責務: 範囲外警告をオレンジ警告、評価失敗をエラーとして一貫整形します。
    static func formulaPreviewBanner(for preview: PIDFormulaEditorPresentation.PreviewResult) -> InlineBanner? {
        if preview.isOutOfRangeWarning { return inlineBanner(errorKey: nil, stopNoticeKey: preview.errorKey) }
        return preview.isSuccess ? nil : inlineBanner(errorKey: preview.errorKey)
    }

    /// エラー・停止通知・通常通知（およびシート内エラー）を優先順位付きでインラインバナーへ変換します。
    ///
    /// 責務: エラー優先で空文字・空白を除外し、1 件の表示バナーを決定します。
    static func inlineBanner(
        errorKey: String?,
        stopNoticeKey: String? = nil,
        noticeKey: String? = nil
    ) -> InlineBanner? {
        let normalize: (String?) -> String? = { raw in
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
        if let error = normalize(errorKey) { return .error(error) }
        if let warning = normalize(stopNoticeKey) { return .warning(warning) }
        if let notice = normalize(noticeKey) { return .notice(notice) }
        return nil
    }

    /// コミュニティ投稿 2 カラムシートのラベル群と送信可否を構築します。
    ///
    /// 責務: 転載禁止同意チェック・匿名維持注記キーと投稿ボタン有効条件を一貫返却します。
    static func submissionSheetLabels(for sheet: PIDExplorerState.SubmissionSheetState) -> SubmissionSheetLabels {
        let hasDisplayName = !sheet.displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return SubmissionSheetLabels(canSubmit: !sheet.isSubmitting && sheet.hasAcceptedLicenseAttestation && hasDisplayName)
    }

    /// 信頼性報告 2 カラムシートのラベル群と送信可否を構築します。
    ///
    /// 責務: 匿名維持注記キーとサンプル数・対象定義に基づく報告送信可否を一貫返却します。
    static func reliabilitySheetLabels(for sheet: PIDExplorerState.ReliabilityReportSheetState) -> ReliabilitySheetLabels {
        ReliabilitySheetLabels(canSubmit: !sheet.isSubmitting && sheet.targetDefinition != nil && sheet.observedSampleCount > 0)
    }

    /// 探索作業モードに対応する表示キーを返します。
    ///
    /// 責務: ライブ探索と過去セッション Hex 数式ラボの切替ラベルキーを解決します。
    static func modeTitleKey(for mode: PIDExplorerState.Mode) -> String {
        switch mode {
        case .liveDiscovery: "pid_explorer.mode.live_discovery"
        case .sessionHexLab: "pid_explorer.mode.session_hex_lab"
        }
    }

    /// 信頼性報告の観測結果種別に対応する表示キーを返します。
    ///
    /// 責務: 5 種の観測結果ピッカー項目をローカライズキーへ変換します。
    static func outcomeTitleKey(for outcome: PIDReliabilityReportOutcome) -> String {
        switch outcome {
        case .successValid: "pid_explorer.report.outcome.success_valid"
        case .successOutOfRange: "pid_explorer.report.outcome.out_of_range"
        case .negativeResponse: "pid_explorer.report.outcome.negative_response"
        case .timeout: "pid_explorer.report.outcome.timeout"
        case .decodeError: "pid_explorer.report.outcome.decode_error"
        }
    }

    /// コミュニティ投稿審査状態に対応する表示キーを返します。
    ///
    /// 責務: 投稿進行状態バッジの文言キーを解決します。
    static func submissionStatusKey(for status: CommunitySubmissionStatus) -> String {
        switch status {
        case .notSubmitted: "pid_explorer.submission_status.not_submitted"
        case .pending: "pid_explorer.submission_status.pending"
        case .approved: "pid_explorer.submission_status.approved"
        case .rejected: "pid_explorer.submission_status.rejected"
        }
    }

    /// 信頼性評価グレードに対応する表示キーを返します。
    ///
    /// 責務: 確信度グレードの表示キーを返します。
    static func reliabilityGradeKey(for grade: PIDReliabilityGrade) -> String {
        switch grade {
        case .insufficient: "pid_explorer.reliability_grade.insufficient"
        case .low: "pid_explorer.reliability_grade.low"
        case .medium: "pid_explorer.reliability_grade.medium"
        case .high: "pid_explorer.reliability_grade.high"
        }
    }

    /// 選択識別子が現在の状態内の有効な候補を指しているかを判定します。
    ///
    /// 責務: フィルタ切替や再読込後に存在しない選択が残らないように検証します。
    private static func isSelectionValid(_ selection: SidebarSelection, in state: PIDExplorerState) -> Bool {
        switch selection {
        case let .candidate(id): return state.filteredCandidates.contains { $0.id == id }
        case let .sessionHex(id): return state.filteredSessionHexEntries.contains { $0.id == id }
        case let .catalogEntry(id): return state.catalogEntries.contains { $0.id == id }
        case .newDraft: return state.hasUnsavedDraft || state.formulaDraft.editingCustomID == nil
        }
    }

    /// ライブ探索候補または過去セッション Hex エントリの選択行要約を生成します。
    ///
    /// 責務: 未校正候補・抽出済み Hex 行の統計情報と由来バッジを要約モデルへ変換します。
    private static func liveOrHexRowPresentation(
        for selection: SidebarSelection,
        in state: PIDExplorerState
    ) -> SelectedRowPresentation? {
        if case let .candidate(id) = selection, let item = state.candidates.first(where: { $0.id == id }) {
            return SelectedRowPresentation(
                selection: selection, formattedCode: item.request.formattedCode, titleText: nil,
                titleFallbackKey: "pid_explorer.row.live_candidate", originBadge: nil, isExperimental: true,
                experimentalBadgeKey: "pid_explorer.badge.experimental", sampleCount: item.sampleCount,
                distinctValueCount: item.distinctValueCount, latestHexText: item.latestHexString,
                statusKey: item.isSelectedForSampling ? "pid_explorer.row.sampling_selected" : nil
            )
        }
        if case let .sessionHex(id) = selection, let item = state.sessionHexEntries.first(where: { $0.id == id }) {
            let badge = item.originKind.map { originBadge(for: PIDExplorerState.OriginBadgeKind(originKind: $0)) }
            return SelectedRowPresentation(
                selection: selection, formattedCode: item.request.formattedCode, titleText: nil,
                titleFallbackKey: item.existingNameKey ?? "pid_explorer.row.unregistered_hex",
                originBadge: badge, isExperimental: true, experimentalBadgeKey: "pid_explorer.badge.experimental",
                sampleCount: item.sampleCount, distinctValueCount: item.distinctValueCount,
                latestHexText: item.latestHexString,
                statusKey: item.isUnregistered ? "pid_explorer.row.unregistered_badge" : nil
            )
        }
        return nil
    }

    /// カタログ項目または新規ドラフトの選択行要約を生成します。
    ///
    /// 責務: 3 種データ元バッジ・投稿状態・未保存ドラフト状態を要約モデルへ変換します。
    private static func catalogOrDraftRowPresentation(
        for selection: SidebarSelection,
        in state: PIDExplorerState
    ) -> SelectedRowPresentation? {
        if case let .catalogEntry(id) = selection, let item = state.catalogEntries.first(where: { $0.id == id }) {
            let hexText = item.customDefinition.map { PIDFormulaEditorPresentation.formatHexString(from: $0.sampleHexPayload) }
            return SelectedRowPresentation(
                selection: selection, formattedCode: item.formattedCode, titleText: item.displayTitle,
                titleFallbackKey: item.definition.nameKey, originBadge: originBadge(for: item.originBadge),
                isExperimental: item.isExperimental, experimentalBadgeKey: "pid_explorer.badge.experimental",
                sampleCount: item.reliabilityScore?.totalObservedSampleCount, distinctValueCount: nil,
                latestHexText: hexText, statusKey: item.communitySubmissionStatus.map(submissionStatusKey(for:))
            )
        }
        guard case .newDraft = selection else { return nil }
        let draft = state.formulaDraft
        let cleanedPID = draft.pidText.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
        let pidValue = UInt16(cleanedPID, radix: 16) ?? 0
        return SelectedRowPresentation(
            selection: .newDraft, formattedCode: OBDPIDRequest(service: draft.service, pid: pidValue).formattedCode,
            titleText: draft.displayName.isEmpty ? nil : draft.displayName,
            titleFallbackKey: "pid_explorer.formula_lab.new_draft_title", originBadge: originBadge(for: .localCustom),
            isExperimental: true, experimentalBadgeKey: "pid_explorer.badge.experimental",
            sampleCount: nil, distinctValueCount: nil,
            latestHexText: draft.sampleHexText.isEmpty ? nil : draft.sampleHexText,
            statusKey: state.hasUnsavedDraft ? "pid_explorer.formula_lab.unsaved_badge" : nil
        )
    }
}
#endif
