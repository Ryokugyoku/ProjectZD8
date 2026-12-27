#if os(iOS)
import SwiftUI
import ZD8Domain

/// Screen #29 のコミュニティ投稿確認および実車観測に基づく信頼性報告シートを `.insetGrouped` で描画します。
struct IOSPIDExplorerSubmissionSheet: View {
    /// シートが表示する操作モードです。
    enum Mode: Identifiable, Hashable {
        /// 独自 PID のコミュニティ投稿確認モードです。
        case communitySubmission
        /// 実車観測に基づく信頼性報告モードです。
        case reliabilityReport

        /// SwiftUI `.sheet(item:)` 用の安定識別子です。
        var id: Self { self }
    }

    /// 表示モードです。
    let mode: Mode
    /// 現在の独自 PID 探索画面全体状態です。
    let state: PIDExplorerState
    /// 型付き操作の送出先です。
    let send: (PIDExplorerAction) -> Void

    /// 投稿確認または信頼性報告のフォーム、信頼性スコア、法務同意、インラインエラーを描画します。
    ///
    /// 責務: `OBDb` 非転載同意と退会時匿名維持注記を明示し、送信失敗時もシート内インラインエラーに留めます。
    var body: some View {
        let compliance = IOSPIDExplorerPresentation.communityComplianceContent(for: state.submissionSheet)
        NavigationStack {
            List {
                switch mode {
                case .communitySubmission:
                    submissionSections(compliance: compliance)
                case .reliabilityReport:
                    reliabilitySections(compliance: compliance)
                }
            }
            .listStyle(.insetGrouped)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(LocalizedStringKey(
                mode == .communitySubmission ? compliance.submissionTitleKey : compliance.reliabilityTitleKey
            ))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { sheetToolbar(compliance: compliance) }
            .task(id: reliabilityTaskIdentifier) {
                if mode == .reliabilityReport, let definition = state.reliabilityReportSheet.targetDefinition {
                    send(.loadReliabilityScore(for: definition, forceRefresh: false))
                }
            }
        }
        .accessibilityIdentifier(
            mode == .communitySubmission ? "ios-pid-explorer-submission-sheet" : "ios-pid-explorer-reliability-sheet"
        )
    }

    /// 信頼性スコア読み込みタスクの識別子です。
    private var reliabilityTaskIdentifier: String {
        guard mode == .reliabilityReport else { return "none" }
        return state.reliabilityReportSheet.targetDefinition?.definitionKey ?? "missing"
    }

    /// 投稿・報告シートのキャンセルおよび送信ツールバー項目です。
    ///
    /// 責務: 同意未済または送信中時は送信ボタンを無効化し、キャンセルでシートを閉じます。
    @ToolbarContentBuilder
    private func sheetToolbar(
        compliance: IOSPIDExplorerPresentation.CommunityComplianceContent
    ) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button(LocalizedStringKey(compliance.cancelButtonKey)) {
                send(mode == .communitySubmission ? .dismissSubmissionSheet : .dismissReliabilityReportSheet)
            }
        }
        ToolbarItem(placement: .confirmationAction) {
            if isCurrentSubmitting {
                ProgressView()
            } else {
                Button(LocalizedStringKey(
                    mode == .communitySubmission ? compliance.submitButtonKey : compliance.reliabilitySubmitButtonKey
                )) {
                    send(mode == .communitySubmission ? .submitCommunityPID : .submitReliabilityReport)
                }
                .tint(DesignColorTokens.accentCyan)
                .disabled(!isCurrentSubmitEnabled(compliance: compliance))
            }
        }
    }

    /// コミュニティ投稿確認モードの読取専用定義・メタデータ入力・同意・匿名維持セクション群です。
    ///
    /// 責務: 送信失敗時のエラーバナーをシート内に残したまま、必要事項と法務同意を確認させます。
    @ViewBuilder
    private func submissionSections(
        compliance: IOSPIDExplorerPresentation.CommunityComplianceContent
    ) -> some View {
        let sheet = state.submissionSheet
        if let banner = IOSPIDExplorerPresentation.submissionInlineBanner(for: sheet) {
            Section {
                IOSPIDExplorerOriginBadge(.inlineBanner(banner))
            }
        }
        if let target = state.customDefinitions.first(where: { $0.id == sheet.targetCustomPIDID }) {
            Section(LocalizedStringKey("pid_explorer.submission.column.definition_preview")) {
                readOnlyDefinitionSummary(target.definition)
                if let score = state.reliabilityScoresByDefinitionKey[target.definition.definitionKey] {
                    reliabilityScoreBlock(score)
                }
            }
        }
        submissionMetadataSection(sheet: sheet)
        submissionComplianceSection(sheet: sheet, compliance: compliance)
    }

    /// 投稿メタデータ（表示名・補足メモ・出典URI・代表Hex・カテゴリ）の入力セクションです。
    ///
    /// 責務: `SubmissionSheetState` の各項目を型付きアクション経由で更新します。
    private func submissionMetadataSection(sheet: PIDExplorerState.SubmissionSheetState) -> some View {
        Section(LocalizedStringKey("pid_explorer.submission.column.metadata_form")) {
            TextField(LocalizedStringKey("pid_explorer.submission.field.display_name"), text: submissionBinding(
                get: { sheet.displayName },
                update: { name in
                    .updateSubmissionSheet(
                        displayName: name, notes: sheet.notes, sourceURI: sheet.sourceURI,
                        sampleHexText: sheet.sampleHexText, canonicalMetricKey: sheet.canonicalMetricKey,
                        category: sheet.category, hasAcceptedLicenseAttestation: sheet.hasAcceptedLicenseAttestation
                    )
                }
            ))
            TextField(LocalizedStringKey("pid_explorer.submission.field.notes"), text: submissionBinding(
                get: { sheet.notes },
                update: { notes in
                    .updateSubmissionSheet(
                        displayName: sheet.displayName, notes: notes, sourceURI: sheet.sourceURI,
                        sampleHexText: sheet.sampleHexText, canonicalMetricKey: sheet.canonicalMetricKey,
                        category: sheet.category, hasAcceptedLicenseAttestation: sheet.hasAcceptedLicenseAttestation
                    )
                }
            ), axis: .vertical)
            .lineLimit(2...4)
            TextField(LocalizedStringKey("pid_explorer.submission.field.source_uri"), text: submissionBinding(
                get: { sheet.sourceURI },
                update: { uri in
                    .updateSubmissionSheet(
                        displayName: sheet.displayName, notes: sheet.notes, sourceURI: uri,
                        sampleHexText: sheet.sampleHexText, canonicalMetricKey: sheet.canonicalMetricKey,
                        category: sheet.category, hasAcceptedLicenseAttestation: sheet.hasAcceptedLicenseAttestation
                    )
                }
            ))
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            TextField(LocalizedStringKey("pid_explorer.submission.field.sample_hex"), text: submissionBinding(
                get: { sheet.sampleHexText },
                update: { hex in
                    .updateSubmissionSheet(
                        displayName: sheet.displayName, notes: sheet.notes, sourceURI: sheet.sourceURI,
                        sampleHexText: hex, canonicalMetricKey: sheet.canonicalMetricKey,
                        category: sheet.category, hasAcceptedLicenseAttestation: sheet.hasAcceptedLicenseAttestation
                    )
                }
            ))
            .designNumericFont(DesignTypographyTokens.body.monospaced())
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
            categoryPicker(sheet: sheet)
        }
    }

    /// カテゴリ選択ピッカーです。
    ///
    /// 責務: 5 系統カテゴリまたは未指定を選択し投稿シート状態へ反映します。
    private func categoryPicker(sheet: PIDExplorerState.SubmissionSheetState) -> some View {
        Picker(LocalizedStringKey("pid_explorer.submission.field.category"), selection: submissionBinding(
            get: { sheet.category },
            update: { category in
                .updateSubmissionSheet(
                    displayName: sheet.displayName, notes: sheet.notes, sourceURI: sheet.sourceURI,
                    sampleHexText: sheet.sampleHexText, canonicalMetricKey: sheet.canonicalMetricKey,
                    category: category, hasAcceptedLicenseAttestation: sheet.hasAcceptedLicenseAttestation
                )
            }
        )) {
            Text(verbatim: "-").tag(OBDPIDCategory?.none)
            ForEach(OBDPIDCategory.allCases, id: \.self) { category in
                Text(LocalizedStringKey(category.titleKey)).tag(Optional(category))
            }
        }
    }

    /// `OBDb` 非転載同意チェックおよびアカウント削除時の匿名維持注記セクションです。
    ///
    /// 責務: 外部 DB 転載禁止の明示同意と退会後の匿名技術データ維持ポリシーを提示します。
    private func submissionComplianceSection(
        sheet: PIDExplorerState.SubmissionSheetState,
        compliance: IOSPIDExplorerPresentation.CommunityComplianceContent
    ) -> some View {
        Section {
            Toggle(isOn: submissionBinding(
                get: { sheet.hasAcceptedLicenseAttestation },
                update: { accepted in
                    .updateSubmissionSheet(
                        displayName: sheet.displayName, notes: sheet.notes, sourceURI: sheet.sourceURI,
                        sampleHexText: sheet.sampleHexText, canonicalMetricKey: sheet.canonicalMetricKey,
                        category: sheet.category, hasAcceptedLicenseAttestation: accepted
                    )
                }
            )) {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(compliance.licenseAttestationLabelKey))
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                    Text(LocalizedStringKey(compliance.licenseAttestationDetailKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-pid-submission-license-toggle")
        } footer: {
            Text(LocalizedStringKey(compliance.anonymityRetentionNoteKey))
                .font(DesignTypographyTokens.caption)
        }
    }

    /// 信頼性報告モードのインラインエラー・対象 PID・閉形式スコア・観測フォーム群です。
    ///
    /// 責務: 既存スコアとグレードを確認した上で実車観測結果とサンプル数を報告します。
    @ViewBuilder
    private func reliabilitySections(
        compliance: IOSPIDExplorerPresentation.CommunityComplianceContent
    ) -> some View {
        let sheet = state.reliabilityReportSheet
        if let banner = IOSPIDExplorerPresentation.reliabilityReportInlineBanner(for: sheet) {
            Section {
                IOSPIDExplorerOriginBadge(.inlineBanner(banner))
            }
        }
        if let definition = sheet.targetDefinition {
            Section(LocalizedStringKey("pid_explorer.report.column.target_definition")) {
                readOnlyDefinitionSummary(definition)
                if let score = state.reliabilityScoresByDefinitionKey[definition.definitionKey] {
                    reliabilityScoreBlock(score)
                }
            }
        }
        Section {
            Picker(LocalizedStringKey("pid_explorer.report.field.outcome"), selection: reportBinding(
                get: { sheet.outcome },
                update: { outcome in
                    .updateReliabilityReportSheet(
                        outcome: outcome,
                        hasReferenceMeterVerification: sheet.hasReferenceMeterVerification,
                        observedSampleCount: sheet.observedSampleCount
                    )
                }
            )) {
                ForEach(PIDReliabilityReportOutcome.allCases, id: \.self) { outcome in
                    Text(LocalizedStringKey(IOSPIDExplorerPresentation.outcomeTitleKey(for: outcome))).tag(outcome)
                }
            }
            Toggle(LocalizedStringKey(compliance.reliabilityReferenceMeterLabelKey), isOn: reportBinding(
                get: { sheet.hasReferenceMeterVerification },
                update: { verified in
                    .updateReliabilityReportSheet(
                        outcome: sheet.outcome,
                        hasReferenceMeterVerification: verified,
                        observedSampleCount: sheet.observedSampleCount
                    )
                }
            ))
            .tint(DesignColorTokens.accentCyan)
            Stepper(value: reportBinding(
                get: { max(1, sheet.observedSampleCount) },
                update: { count in
                    .updateReliabilityReportSheet(
                        outcome: sheet.outcome,
                        hasReferenceMeterVerification: sheet.hasReferenceMeterVerification,
                        observedSampleCount: count
                    )
                }
            ), in: 1...10000) {
                HStack {
                    Text(LocalizedStringKey("pid_explorer.report.field.sample_count"))
                    Spacer()
                    Text("\(max(1, sheet.observedSampleCount))")
                        .designNumericFont(DesignTypographyTokens.body.weight(.semibold))
                }
            }
        } header: {
            Text(LocalizedStringKey("pid_explorer.report.column.observation_form"))
        } footer: {
            Text(LocalizedStringKey(compliance.reliabilityAnonymityNoteKey))
                .font(DesignTypographyTokens.caption)
        }
    }

    /// 対象 PID の読取専用概要（要求コード・数式・単位・車種型式）を描画します。
    ///
    /// 責務: 投稿・報告対象としてロックされた技術定義を等幅数字で明確に確認表示します。
    private func readOnlyDefinitionSummary(_ definition: OBDPIDDefinition) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(verbatim: definition.request.formattedCode)
                    .designNumericFont(DesignTypographyTokens.cardTitle.monospaced())
                if let modelCode = definition.vehicleModelCode, !modelCode.isEmpty {
                    VehicleModelBadge(modelCode: modelCode)
                        .scaleEffect(0.75)
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                if definition.verificationStatus == .experimental {
                    IOSPIDExplorerOriginBadge(.experimentalPill)
                }
            }
            if let formula = definition.formula, !formula.isEmpty {
                let unitText = definition.unit.isEmpty ? "" : " (\(definition.unit))"
                Text(verbatim: "\(formula)\(unitText)")
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 閉形式信頼性スコア（%）と確信度グレード・報告者件数を描画します。
    ///
    /// 責務: 信頼性スコア・失敗率・報告者数・サンプル数を `.monospacedDigit()` で表示します。
    private func reliabilityScoreBlock(_ score: PIDReliabilityScore) -> some View {
        let percent = Int((score.normalizedScore * 100).rounded())
        let gradeTint = gradeColor(for: score.grade)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: "\(percent)%")
                .designNumericFont(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(gradeTint)
            DesignStatusCapsuleBadge(
                titleKey: IOSPIDExplorerPresentation.reliabilityGradeKey(for: score.grade),
                foregroundColor: gradeTint,
                backgroundColor: gradeTint.opacity(0.14)
            )
            Spacer(minLength: DesignSpacingTokens.xs)
            Text(verbatim: "n=\(score.uniqueReporterCount) / \(score.totalObservedSampleCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 信頼性グレードに対応する強調色を返します。
    ///
    /// 責務: 高信頼はグリーン、中信頼はシアン、低信頼はオレンジ、不足はニュートラルへ割り当てます。
    private func gradeColor(for grade: PIDReliabilityGrade) -> Color {
        switch grade {
        case .high: DesignColorTokens.connectedGreen
        case .medium: DesignColorTokens.accentCyan
        case .low: DesignColorTokens.warningPeakOrange
        case .insufficient: DesignColorTokens.textSecondary
        }
    }

    /// 投稿・報告シートの現在モードにおける送信中フラグです。
    private var isCurrentSubmitting: Bool {
        mode == .communitySubmission ? state.submissionSheet.isSubmitting : state.reliabilityReportSheet.isSubmitting
    }

    /// 投稿・報告シートの送信ボタン有効状態を判定します。
    ///
    /// 責務: 同意必須・非送信中・有効サンプル数の条件に応じて送信可否を返します。
    private func isCurrentSubmitEnabled(
        compliance: IOSPIDExplorerPresentation.CommunityComplianceContent
    ) -> Bool {
        mode == .communitySubmission
            ? compliance.canSubmit
            : IOSPIDExplorerPresentation.canSubmitReliabilityReport(state.reliabilityReportSheet)
    }

    /// 投稿シート入力値から `PIDExplorerAction` を送出する双方向バインディングを生成します。
    ///
    /// 責務: View 内にローカル複製状態を持たず、`PIDExplorerModel` への型付きアクション送出へ直結します。
    private func submissionBinding<Value>(
        get: @escaping () -> Value,
        update: @escaping (Value) -> PIDExplorerAction
    ) -> Binding<Value> {
        Binding(get: get, set: { send(update($0)) })
    }

    /// 信頼性報告シート入力値から `PIDExplorerAction` を送出する双方向バインディングを生成します。
    ///
    /// 責務: 観測結果・参照器裏取り・サンプル数変更を直接 `PIDExplorerAction` へ変換します。
    private func reportBinding<Value>(
        get: @escaping () -> Value,
        update: @escaping (Value) -> PIDExplorerAction
    ) -> Binding<Value> {
        Binding(get: get, set: { send(update($0)) })
    }
}
#endif
