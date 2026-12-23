import Foundation
import ZD8Domain

/// `VehicleManagementModel` の車両諸元自動補完・書類 OCR・差分プレビュー制御を担当します。
extension VehicleManagementModel {
    /// 諸元自動補完・書類 OCR・差分プレビューに関する操作を振り分けます。
    ///
    /// 責務: シート開閉・非同期検索・OCR 実行・差分プレビュー操作を単一責務の補助関数へ委譲します。
    /// - Parameter action: 車両管理アクション。
    func handleSpecificationLookupAction(_ action: VehicleManagementAction) {
        switch action {
        case let .specificationLookupSheetPresented(currentProfile):
            presentSpecificationLookupSheet(currentProfile: currentProfile)
        case .specificationLookupSheetDismissed:
            cancelSpecificationLookupAndReset(resetPatch: false)
        case .specificationLookupCancelled:
            cancelInFlightSpecificationLookup()
        case let .specificationCatalogSearchRequested(query, currentProfile):
            startCatalogSpecificationSearch(query: query, currentProfile: currentProfile)
        case let .specificationDocumentOCRRequested(source, currentProfile):
            startDocumentOCRSpecificationExtraction(source: source, currentProfile: currentProfile)
        case .specificationLookupErrorCleared:
            state.specificationLookup.failureKey = nil
        default:
            handleSpecificationDiffAction(action)
        }
    }

    /// 差分プレビューの選択・項目切替・適用・戻る操作を処理します。
    ///
    /// 責務: 採用選択と `editingVehicle` / `specificationRevision` への反映を純粋差分モデル経由で実行します。
    /// - Parameter action: 差分プレビュー操作アクション。
    private func handleSpecificationDiffAction(_ action: VehicleManagementAction) {
        switch action {
        case let .specificationSuggestionSelected(suggestion, currentProfile):
            selectSpecificationSuggestion(suggestion, currentProfile: currentProfile)
        case let .specificationDiffFieldToggled(field):
            state.specificationLookup.diffPreview = state.specificationLookup.diffPreview?.toggling(field: field)
        case let .specificationDiffAllSelectionChanged(isSelected):
            let current = state.specificationLookup.diffPreview
            state.specificationLookup.diffPreview = isSelected ? current?.selectingAll() : current?.deselectingAll()
        case .specificationDiffApplied:
            applySpecificationDiffPreview()
        case .specificationDiffReturned:
            state.specificationLookup.diffPreview = nil
        default:
            handleWebSpecificationLookupAction(action)
        }
    }

    /// 進行中の諸元検索・書類 OCR・Web 抽出タスクをすべて取り消します。
    ///
    /// 責務: アカウント切替・編集終了・新規検索開始時に古い非同期タスクを確実に停止します。
    func cancelSpecificationLookupTasks() {
        specificationLookupTask?.cancel()
        specificationLookupTask = nil
        documentOCRTask?.cancel()
        documentOCRTask = nil
        webSpecificationLookupTask?.cancel()
        webSpecificationLookupTask = nil
    }

    /// 進行中の検索・OCR タスクだけを停止し、補完シートと入力中フォームを維持したまま待機状態へ戻します。
    ///
    /// 責務: 処理中バナーのキャンセル操作時にシート全体を閉じず、直前の表示コンテキストと検索フォームを保持します。
    private func cancelInFlightSpecificationLookup() {
        cancelSpecificationLookupTasks()
        state.specificationLookup.phase = .idle
        state.specificationLookup.failureKey = nil
    }

    /// 諸元補完・OCR タスクを取り消し、補完状態を安全に初期化します。
    ///
    /// 責務: キャンセル・編集終了・車両切替・削除時に進行中処理と一時補完データを解放します。
    /// - Parameter resetPatch: `lastAppliedSpecificationPatch` まで初期化する場合に `true`。
    func cancelSpecificationLookupAndReset(resetPatch: Bool) {
        cancelSpecificationLookupTasks()
        if resetPatch {
            state.specificationLookup.resetSession()
        } else {
            state.specificationLookup.resetTransientLookupState()
        }
    }

    /// 現在の編集セッションおよびアカウント世代が諸元補完開始時点と一致するかを判定します。
    ///
    /// 責務: 非同期処理完了時にアカウント切替・車両切替・編集終了・キャンセルが発生していた場合の結果反映を防ぎます。
    func isCurrentSpecificationLookupSession(
        expectedAccount: String?,
        expectedGeneration: UInt,
        expectedEditingSessionID: UUID
    ) -> Bool {
        !Task.isCancelled
            && accountGeneration == expectedGeneration
            && accountIdentifier == expectedAccount
            && state.editingVehicle != nil
            && state.editingSessionID == expectedEditingSessionID
    }

    /// 車両諸元自動補完・書類 OCR シートを開きます。
    ///
    /// 責務: 編集中プロフィールが存在する場合のみシート表示を開き、現在ドラフト基準値を更新します。
    private func presentSpecificationLookupSheet(currentProfile: VehicleProfile?) {
        guard state.editingVehicle != nil else { return }
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        state.specificationLookup.failureKey = nil
        state.specificationLookup.isSheetPresented = true
    }

    /// オフライン車種辞書・VIN 判定による諸元検索タスクを開始します。
    ///
    /// 責務: 先行タスクを停止した上で現在ドラフト基準と `localeProvider()` から安全な検索クエリを組み立てて照会します。
    private func startCatalogSpecificationSearch(
        query: VehicleSpecificationQuery?,
        currentProfile: VehicleProfile?
    ) {
        guard let editingVehicle = state.editingVehicle,
              let capturedEditingSessionID = state.editingSessionID else { return }
        cancelSpecificationLookupTasks()
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        let baseline = state.specificationLookup.targetDraftProfile ?? editingVehicle
        let safeQuery = makeSafeCatalogQuery(from: query, baseline: baseline)
        let lookupPort = specificationLookupPort
        let capturedAccount = accountIdentifier
        let capturedGeneration = accountGeneration

        state.specificationLookup.isSheetPresented = true
        state.specificationLookup.phase = .searchingCatalog
        state.specificationLookup.failureKey = nil
        state.specificationLookup.warningKey = nil
        state.specificationLookup.diffPreview = nil
        state.specificationLookup.suggestions = []
        state.specificationLookup.hasSearchedCatalog = false
        state.specificationLookup.hasSearchedNHTSA = false

        specificationLookupTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let suggestions = try await lookupPort.lookupSpecifications(matching: safeQuery)
                self?.applyCatalogSpecificationSearchSuccess(
                    suggestions,
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            } catch is CancellationError {
                return
            } catch {
                self?.applyCatalogSpecificationSearchFailure(
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            }
        }
    }

    /// オフライン辞書検索の成功結果を、編集セッションとアカウント世代一致時のみ反映します。
    ///
    /// 責務: 候補 1 件時は即座に差分プレビューを生成し、複数件時は選択一覧を保持します。
    private func applyCatalogSpecificationSearchSuccess(
        _ suggestions: [VehicleSpecificationSuggestion],
        expectedAccount: String?,
        expectedGeneration: UInt,
        expectedEditingSessionID: UUID
    ) {
        guard isCurrentSpecificationLookupSession(
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration,
            expectedEditingSessionID: expectedEditingSessionID
        ) else {
            return
        }
        state.specificationLookup.phase = .idle
        state.specificationLookup.suggestions = suggestions
        state.specificationLookup.hasSearchedCatalog = true
        if suggestions.count == 1,
           let baseline = state.specificationLookup.targetDraftProfile ?? state.editingVehicle {
            state.specificationLookup.diffPreview = VehicleSpecificationDiffPreview(
                currentProfile: baseline,
                suggestion: suggestions[0]
            )
        }
    }

    /// オフライン辞書検索の失敗結果を、世代一致時のみエラーキーへ反映しドラフトを保持します。
    ///
    /// 責務: 失敗時も `editingVehicle` や手入力を破壊せず静的エラーキーだけを設定します。
    private func applyCatalogSpecificationSearchFailure(
        expectedAccount: String?,
        expectedGeneration: UInt,
        expectedEditingSessionID: UUID
    ) {
        guard isCurrentSpecificationLookupSession(
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration,
            expectedEditingSessionID: expectedEditingSessionID
        ) else {
            return
        }
        state.specificationLookup.phase = .idle
        state.specificationLookup.failureKey = "garage.spec_lookup.error.catalog"
    }

    /// 書類画像または PDF から OCR・構造化抽出を行う非同期タスクを開始します。
    ///
    /// 責務: シート表示中かつ編集中セッションのみ受理し、待機中 `self` を強保持せず OCR と抽出を連結実行します。
    private func startDocumentOCRSpecificationExtraction(
        source: VehicleDocumentSource,
        currentProfile: VehicleProfile?
    ) {
        guard state.editingVehicle != nil,
              state.specificationLookup.isSheetPresented,
              let capturedEditingSessionID = state.editingSessionID else { return }
        cancelSpecificationLookupTasks()
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        let ocrPort = documentOCRPort
        let extractionPort = specificationExtractionPort
        let capturedAccount = accountIdentifier
        let capturedGeneration = accountGeneration

        state.specificationLookup.phase = .runningOCR
        state.specificationLookup.failureKey = nil
        state.specificationLookup.warningKey = nil
        state.specificationLookup.diffPreview = nil
        state.specificationLookup.suggestions = []
        state.specificationLookup.hasSearchedCatalog = false
        state.specificationLookup.hasSearchedNHTSA = false

        documentOCRTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let nonPIIText = try await ocrPort.extractNonPIIText(from: source)
                guard let extractionLocale = self?.prepareSpecificationExtractionPhase(
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                ) else {
                    return
                }
                try Task.checkCancellation()
                let suggestion = try await extractionPort.extractSpecification(
                    from: nonPIIText,
                    sourceKind: .documentOCR,
                    sourceURL: nil,
                    locale: extractionLocale
                )
                self?.applyDocumentOCRExtractionSuccess(
                    suggestion,
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            } catch is CancellationError {
                return
            } catch let ocrError as VehicleDocumentOCRError {
                self?.handleDocumentOCRExtractionFailure(
                    key: Self.ocrFailureKey(for: ocrError),
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            } catch {
                self?.handleDocumentOCRExtractionFailure(
                    key: "garage.spec_lookup.error.extraction_failed",
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            }
        }
    }

    /// OCR または Web 取得完了後にセッション整合を検証し、構造化抽出フェーズへ遷移して現在ロケールを返します。
    ///
    /// 責務: 抽出 `await` の前に `self` 強参照を残さずフェーズ遷移とロケール取得だけを同期実行します。
    func prepareSpecificationExtractionPhase(
        expectedAccount: String?,
        expectedGeneration: UInt,
        expectedEditingSessionID: UUID
    ) -> Locale? {
        guard isCurrentSpecificationLookupSession(
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration,
            expectedEditingSessionID: expectedEditingSessionID
        ) else {
            return nil
        }
        state.specificationLookup.phase = .extractingSpecification
        return localeProvider()
    }

    /// 構造化抽出の完了結果を世代検証のうえ補完状態へ反映します。
    ///
    /// 責務: 生テキストや原本を保持せず、有効候補があれば差分プレビューを生成します。
    private func applyDocumentOCRExtractionSuccess(
        _ suggestion: VehicleSpecificationSuggestion?,
        expectedAccount: String?,
        expectedGeneration: UInt,
        expectedEditingSessionID: UUID
    ) {
        guard isCurrentSpecificationLookupSession(
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration,
            expectedEditingSessionID: expectedEditingSessionID
        ) else {
            return
        }
        state.specificationLookup.phase = .idle
        applyExtractedOCRSuggestion(suggestion)
    }

    /// 書類抽出で得られた候補を差分プレビューへ反映するか、項目なしエラーを設定します。
    ///
    /// 責務: 抽出結果の有無に応じた補完状態更新を行い、編集中プロフィールや写真は変更しません。
    private func applyExtractedOCRSuggestion(_ suggestion: VehicleSpecificationSuggestion?) {
        guard let suggestion else {
            state.specificationLookup.suggestions = []
            state.specificationLookup.failureKey = "garage.spec_lookup.error.no_fields"
            return
        }
        state.specificationLookup.suggestions = [suggestion]
        if let baseline = state.specificationLookup.targetDraftProfile ?? state.editingVehicle {
            state.specificationLookup.diffPreview = VehicleSpecificationDiffPreview(
                currentProfile: baseline,
                suggestion: suggestion
            )
        }
    }

    /// 書類 OCR / 抽出失敗時に世代一致を検証した上でエラーキーのみ反映します。
    ///
    /// 責務: 失敗時も `editingVehicle` や手入力を一切失わず、生テキストを含まない静的ローカライズキーだけを提示します。
    private func handleDocumentOCRExtractionFailure(
        key: String,
        expectedAccount: String?,
        expectedGeneration: UInt,
        expectedEditingSessionID: UUID
    ) {
        guard isCurrentSpecificationLookupSession(
            expectedAccount: expectedAccount,
            expectedGeneration: expectedGeneration,
            expectedEditingSessionID: expectedEditingSessionID
        ) else {
            return
        }
        state.specificationLookup.phase = .idle
        state.specificationLookup.failureKey = key
    }

    /// 選択された補完候補から現在ドラフトに対する差分プレビューを生成します。
    ///
    /// 責務: 最新の比較基準プロフィールと候補から既存値保護付きのプレビューを構築します。
    private func selectSpecificationSuggestion(
        _ suggestion: VehicleSpecificationSuggestion,
        currentProfile: VehicleProfile?
    ) {
        guard let editingVehicle = state.editingVehicle else { return }
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        let baseline = state.specificationLookup.targetDraftProfile ?? editingVehicle
        state.specificationLookup.failureKey = nil
        state.specificationLookup.diffPreview = VehicleSpecificationDiffPreview(
            currentProfile: baseline,
            suggestion: suggestion
        )
    }

    /// 確認済み差分プレビューの採用項目だけを編集中プロフィールとドラフトパッチへ反映します。
    ///
    /// 責務: 未採用項目・写真・手入力・識別子を破壊せず `editingVehicle` と `specificationRevision` を更新し、補完シートを閉じます。
    private func applySpecificationDiffPreview() {
        guard let editingVehicle = state.editingVehicle,
              let diffPreview = state.specificationLookup.diffPreview else {
            return
        }
        cancelSpecificationLookupTasks()
        let patch = diffPreview.makeDraftPatch()
        state.editingVehicle = patch.applying(to: editingVehicle)
        state.specificationLookup.lastAppliedSpecificationPatch = patch
        state.specificationLookup.specificationRevision += 1
        state.specificationLookup.resetTransientLookupState()
    }

    /// VIN 送信許可を必ず `false` とし、現在ロケールを注入した安全なオフライン検索クエリを組み立てます。
    ///
    /// 責務: 呼び出し元指定条件または編集中プロフィールから、外部送信しない検索条件を生成します。
    private func makeSafeCatalogQuery(
        from explicitQuery: VehicleSpecificationQuery?,
        baseline: VehicleProfile
    ) -> VehicleSpecificationQuery {
        if let explicitQuery {
            return VehicleSpecificationQuery(
                vin: nonEmptyTrimmed(explicitQuery.vin),
                modelCode: nonEmptyTrimmed(explicitQuery.modelCode),
                manufacturer: nonEmptyTrimmed(explicitQuery.manufacturer),
                name: nonEmptyTrimmed(explicitQuery.name),
                modelYear: explicitQuery.modelYear,
                locale: localeProvider(),
                allowVINTransmission: false
            )
        }
        return VehicleSpecificationQuery(
            vin: nonEmptyTrimmed(baseline.vin),
            modelCode: nonEmptyTrimmed(baseline.modelCode),
            manufacturer: nonEmptyTrimmed(baseline.manufacturer),
            name: nonEmptyTrimmed(baseline.name),
            modelYear: baseline.modelYear,
            locale: localeProvider(),
            allowVINTransmission: false
        )
    }

    /// 書類 OCR の型付き失敗理由をローカライズキーへ変換します。
    ///
    /// 責務: 生テキストや OS エラー詳細を含まない安全な表示キーを返します。
    private static func ocrFailureKey(for error: VehicleDocumentOCRError) -> String {
        switch error {
        case .emptyInput, .emptyRecognizedText:
            return "garage.spec_lookup.error.ocr_empty"
        case .fileTooLarge:
            return "garage.spec_lookup.error.ocr_file_too_large"
        case .unreadableDocument:
            return "garage.spec_lookup.error.ocr_unreadable"
        case .recognitionFailed:
            return "garage.spec_lookup.error.ocr_failed"
        }
    }

    /// 前後空白を除去して非空の文字列のみ返します。
    ///
    /// 責務: 空文字を検索条件として扱わないよう正規化します。
    private func nonEmptyTrimmed(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
