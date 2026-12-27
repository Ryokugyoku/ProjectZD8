#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS コミュニティ投稿確認および実車信頼性報告（Screen #29 2 カラムシート）を描画します。
struct MacOSPIDExplorerSubmissionSheet: View {
    /// 表示するシートの種別と状態スナップショットです。
    enum SheetMode: Equatable {
        /// コミュニティ投稿確認シートです。
        case submission(PIDExplorerState.SubmissionSheetState)
        /// 実車観測に基づく信頼性報告シートです。
        case reliabilityReport(PIDExplorerState.ReliabilityReportSheetState)
    }

    /// 現在のシートモードと状態スナップショットです。
    let mode: SheetMode
    /// 対象独自定義またはカタログ項目（任意）です。
    let customDefinition: CustomOBDPIDDefinition?
    /// 対象定義の現在信頼性スコア（任意）です。
    let reliabilityScore: PIDReliabilityScore?
    /// 操作送出先です。
    let send: (PIDExplorerAction) -> Void

    /// Screen #29 の 2 カラムレイアウト（左: 信頼性スコア・報告・定義要約 / 右: 投稿または報告フォーム・同意・エラー）を描画します。
    ///
    /// 責務: コミュニティ投稿（外部 DB 非転載同意必須）と信頼性報告の双方を 2 カラム構成かつインライン検証付きで提供します。
    var body: some View {
        VStack(spacing: 0) {
            sheetHeader
            hairlineDivider
            twoColumnBody
            hairlineDivider
            sheetFooter
        }
        .frame(
            minWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMinWidth,
            idealWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetIdealWidth,
            maxWidth: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMaxWidth,
            minHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMinHeight,
            idealHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetIdealHeight,
            maxHeight: MacOSVehicleManagementMetrics.pidExplorerSubmissionSheetMaxHeight
        )
        .background(DesignColorTokens.backgroundPrimary)
        .task(id: reliabilityTaskIdentifier) {
            if case let .reliabilityReport(report) = mode,
               let definition = report.targetDefinition {
                send(.loadReliabilityScore(for: definition, forceRefresh: false))
            }
        }
        .accessibilityIdentifier("macos-pid-explorer-submission-sheet")
    }

    /// 信頼性スコア読み込みタスクの識別子です。
    private var reliabilityTaskIdentifier: String {
        guard case let .reliabilityReport(report) = mode else { return "none" }
        return report.targetDefinition?.definitionKey ?? "missing"
    }

    /// シート上部のタイトルバーです。
    private var sheetHeader: some View {
        let titleKey: String = switch mode {
        case .submission: "pid_explorer.submission.title"
        case .reliabilityReport: "pid_explorer.report.title"
        }
        return HStack {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// 左ペイン（信頼性スコア/報告・定義概要・匿名注記）と右ペイン（入力フォーム・同意・エラー）の 2 カラム本体です。
    private var twoColumnBody: some View {
        HStack(alignment: .top, spacing: 0) {
            leftScoreAndSummaryColumn
                .frame(width: 290)
                .frame(maxHeight: .infinity, alignment: .top)
                .background(DesignColorTokens.backgroundElevated)
            Rectangle().fill(DesignColorTokens.separator).frame(width: 1)
            rightFormColumn
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    /// 左カラム: 対象定義の要約・信頼性スコア＆報告導線・退会時匿名維持注記を表示します。
    private var leftScoreAndSummaryColumn: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                targetSummaryCard
                reliabilityScoreCard
                anonymityRetentionNotice
            }
            .padding(DesignSpacingTokens.lg)
        }
    }

    /// 対象 PID のコード・数式・単位を表示する左カラム内要約カードです。
    @ViewBuilder
    private var targetSummaryCard: some View {
        let def: OBDPIDDefinition? = switch mode {
        case .submission: customDefinition?.definition
        case let .reliabilityReport(report): report.targetDefinition
        }
        if let def {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("pid_explorer.submission.field.definition_summary")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Text(def.request.formattedCode)
                    .designNumericFont(DesignTypographyTokens.cardTitle.monospaced())
                if let formula = def.formula, !formula.isEmpty {
                    Text(formula)
                        .font(.system(.callout, design: .monospaced))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                if !def.unit.isEmpty {
                    Text(def.unit)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        }
    }

    /// 信頼性スコア・確信度グレード・独立報告者数と「信頼性を報告」ボタンを表示するカードです。
    private var reliabilityScoreCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("pid_explorer.report.column.target_definition")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            if let score = reliabilityScore {
                let summary = PIDExplorerDisplayFormatting.reliabilityMetricsSummary(for: score)
                let tint = reliabilityToneColor(for: summary.tone)
                HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
                    Text(verbatim: summary.scorePercentText)
                        .font(DesignTypographyTokens.kpiValue)
                        .foregroundStyle(tint)
                    DesignStatusCapsuleBadge(
                        titleKey: summary.gradeKey,
                        foregroundColor: tint,
                        backgroundColor: tint.opacity(0.14)
                    )
                }
                let samples = summary.totalSampleCount
                let reporters = summary.uniqueReporterCount
                let failText = summary.failurePercentText
                let verified = summary.referenceVerifiedCount
                Text(
                    "pid_explorer.reliability.metrics_summary \(samples) \(reporters) \(failText) \(verified)"
                )
                .designNumericFont(DesignTypographyTokens.caption.monospaced())
                .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                Text("pid_explorer.reliability_grade.insufficient")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if case .submission = mode, let def = customDefinition?.definition {
                Button("pid_explorer.report.submit") {
                    send(.dismissSubmissionSheet)
                    send(.presentReliabilityReportSheet(def))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        .accessibilityIdentifier("macos-pid-explorer-sheet-reliability-card")
    }

    /// 信頼性トーンに対応する配色トークンを返します。
    ///
    /// 責務: iOS 版基準に準拠した 4 段階の信頼性評価色を返します。
    private func reliabilityToneColor(for tone: PIDExplorerDisplayFormatting.ReliabilityTone) -> Color {
        switch tone {
        case .healthyGreen: DesignColorTokens.connectedGreen
        case .accentCyan: DesignColorTokens.accentCyan
        case .warningOrange: DesignColorTokens.warningPeakOrange
        case .neutral: DesignColorTokens.textSecondary
        }
    }

    /// アカウント削除時の匿名技術データ維持・個人紐付け消去注記を表示します。
    private var anonymityRetentionNotice: some View {
        let noteKey: String = switch mode {
        case .submission: "pid_explorer.submission.anonymity_retention_note"
        case .reliabilityReport: "pid_explorer.report.anonymity_retention_note"
        }
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: "lock.shield")
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(noteKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        .accessibilityIdentifier("macos-pid-explorer-sheet-anonymity-note")
    }

    /// 右カラム: シート種別に応じたフォーム・安全検証・`OBDb` 非転載同意チェック・インラインエラーを描画します。
    @ViewBuilder
    private var rightFormColumn: some View {
        ScrollView {
            switch mode {
            case let .submission(sheet):
                submissionFormContent(sheet)
            case let .reliabilityReport(sheet):
                reliabilityReportFormContent(sheet)
            }
        }
    }

    /// コミュニティ投稿フォーム本体（入力欄・インラインエラー・`OBDb` 等外部 DB 非転載同意チェック）です。
    ///
    /// 責務: 入力更新を型付き Action へ即座に送出し、必須同意チェック未済時は送信を抑止します。
    private func submissionFormContent(_ sheet: PIDExplorerState.SubmissionSheetState) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("pid_explorer.submission.column.metadata_form")
                .font(DesignTypographyTokens.cardTitle)
            labeledField("pid_explorer.submission.field.display_name", text: submissionBinding(sheet, \.displayName))
            labeledField("pid_explorer.submission.field.notes", text: submissionBinding(sheet, \.notes))
            labeledField("pid_explorer.submission.field.sample_hex", text: submissionBinding(sheet, \.sampleHexText), monospaced: true)
            labeledField("pid_explorer.submission.field.source_uri", text: submissionBinding(sheet, \.sourceURI), monospaced: true)
            categoryPicker(for: sheet)
            licenseAttestationCard(for: sheet)
            if let banner = MacOSPIDExplorerPresentation.inlineBanner(errorKey: sheet.inlineErrorKey) {
                MacOSPIDExplorerOriginBadge(variant: .inlineBanner(banner))
            }
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// コミュニティ投稿シート内のカテゴリ選択行です。
    ///
    /// 責務: 5 系統カテゴリを選択または未選択にし、更新 Action を送出します。
    private func categoryPicker(for sheet: PIDExplorerState.SubmissionSheetState) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("pid_explorer.submission.field.category")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Picker("", selection: submissionBinding(sheet, \.category)) {
                Text(verbatim: "—").tag(Optional<OBDPIDCategory>.none)
                ForEach(OBDPIDCategory.allCases, id: \.self) { category in
                    Text(LocalizedStringKey(category.nameKey)).tag(Optional(category))
                }
            }
            .labelsHidden()
        }
    }

    /// 外部 DB（`OBDb` 等）転載禁止の必須同意チェックボックスカードです。
    ///
    /// 責務: 法務・ライセンス同意トグルと詳細注記を明確に提示します。
    private func licenseAttestationCard(for sheet: PIDExplorerState.SubmissionSheetState) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Toggle(isOn: submissionBinding(sheet, \.hasAcceptedLicenseAttestation)) {
                Text("pid_explorer.submission.license_attestation")
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.checkbox)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-pid-explorer-license-checkbox")

            Text("pid_explorer.submission.license_attestation_detail")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundSecondary, in: shape)
        .overlay { shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1) }
    }

    /// 信頼性報告フォーム本体（観測結果・サンプル数・参照器裏取りチェック・インラインエラー）です。
    ///
    /// 責務: 実車観測結果とサンプル数を入力し、エラー発生時はシートを閉じずにインライン表示します。
    private func reliabilityReportFormContent(_ sheet: PIDExplorerState.ReliabilityReportSheetState) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("pid_explorer.report.column.observation_form")
                .font(DesignTypographyTokens.cardTitle)
            VStack(alignment: .leading, spacing: 2) {
                Text("pid_explorer.report.field.outcome")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Picker("", selection: reportBinding(sheet, \.outcome)) {
                    ForEach(PIDReliabilityReportOutcome.allCases, id: \.self) { outcome in
                        Text(LocalizedStringKey(MacOSPIDExplorerPresentation.outcomeTitleKey(for: outcome))).tag(outcome)
                    }
                }
                .labelsHidden()
            }
            HStack(spacing: DesignSpacingTokens.md) {
                Text("pid_explorer.report.field.sample_count")
                    .font(DesignTypographyTokens.subheadline)
                Text(verbatim: "\(sheet.observedSampleCount)")
                    .designNumericFont(DesignTypographyTokens.cardTitle.monospaced())
                Stepper("", value: reportBinding(sheet, \.observedSampleCount), in: 1...10000)
                    .labelsHidden()
            }
            Toggle(isOn: reportBinding(sheet, \.hasReferenceMeterVerification)) {
                Text("pid_explorer.report.reference_meter_verification")
                    .font(DesignTypographyTokens.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .toggleStyle(.checkbox)
            .tint(DesignColorTokens.accentCyan)
            if let banner = MacOSPIDExplorerPresentation.inlineBanner(errorKey: sheet.inlineErrorKey) {
                MacOSPIDExplorerOriginBadge(variant: .inlineBanner(banner))
            }
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// シート下部のキャンセル・送信ボタンフッターです。
    private var sheetFooter: some View {
        HStack {
            Spacer(minLength: 0)
            switch mode {
            case let .submission(sheet):
                let labels = MacOSPIDExplorerPresentation.submissionSheetLabels(for: sheet)
                Button(LocalizedStringKey(labels.cancelButtonKey)) { send(.dismissSubmissionSheet) }
                    .buttonStyle(.bordered)
                Button(LocalizedStringKey(labels.submitButtonKey)) { send(.submitCommunityPID) }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.accentCyan)
                    .disabled(!labels.canSubmit)
                    .accessibilityIdentifier("macos-pid-explorer-submit-community")
            case let .reliabilityReport(sheet):
                let labels = MacOSPIDExplorerPresentation.reliabilitySheetLabels(for: sheet)
                Button(LocalizedStringKey(labels.cancelButtonKey)) { send(.dismissReliabilityReportSheet) }
                    .buttonStyle(.bordered)
                Button(LocalizedStringKey(labels.submitButtonKey)) { send(.submitReliabilityReport) }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.accentCyan)
                    .disabled(!labels.canSubmit)
                    .accessibilityIdentifier("macos-pid-explorer-submit-report")
            }
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// ラベル付きテキスト入力欄を構築します。
    ///
    /// 責務: フォーム項目のラベル・テキストフィールド・等幅切替を統一レイアウトで生成します。
    private func labeledField(_ titleKey: String, text: Binding<String>, monospaced: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            TextField("", text: text)
                .textFieldStyle(.roundedBorder)
                .font(monospaced ? .system(.callout, design: .monospaced) : DesignTypographyTokens.body)
        }
    }

    /// 投稿シート状態の任意フィールドを `updateSubmissionSheet` へ接続する `Binding` を生成します。
    ///
    /// 責務: 投稿シート内の全入力項目を一貫した型付きアクションで更新します。
    private func submissionBinding<Value>(
        _ sheet: PIDExplorerState.SubmissionSheetState,
        _ keyPath: WritableKeyPath<PIDExplorerState.SubmissionSheetState, Value>
    ) -> Binding<Value> {
        Binding(
            get: { sheet[keyPath: keyPath] },
            set: { newValue in
                var next = sheet
                next[keyPath: keyPath] = newValue
                send(.updateSubmissionSheet(
                    displayName: next.displayName, notes: next.notes, sourceURI: next.sourceURI,
                    sampleHexText: next.sampleHexText, canonicalMetricKey: next.canonicalMetricKey,
                    category: next.category, hasAcceptedLicenseAttestation: next.hasAcceptedLicenseAttestation
                ))
            }
        )
    }

    /// 信頼性報告シート状態の任意フィールドを `updateReliabilityReportSheet` へ接続する `Binding` を生成します。
    ///
    /// 責務: 信頼性報告シート内の入力項目を一貫した型付きアクションで更新します。
    private func reportBinding<Value>(
        _ sheet: PIDExplorerState.ReliabilityReportSheetState,
        _ keyPath: WritableKeyPath<PIDExplorerState.ReliabilityReportSheetState, Value>
    ) -> Binding<Value> {
        Binding(
            get: { sheet[keyPath: keyPath] },
            set: { newValue in
                var next = sheet
                next[keyPath: keyPath] = newValue
                send(.updateReliabilityReportSheet(
                    outcome: next.outcome,
                    hasReferenceMeterVerification: next.hasReferenceMeterVerification,
                    observedSampleCount: next.observedSampleCount
                ))
            }
        )
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
    }
}
#endif
