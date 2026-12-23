import Foundation
import ZD8Domain

/// `VehicleManagementModel` の NHTSA 明示 VIN 照会・Web URL 取得・選択テキスト抽出を担当します。
extension VehicleManagementModel {
    /// NHTSA vPIC 照会および Web URL・選択テキスト抽出に関するアクションを振り分けます。
    ///
    /// 責務: `+SpecificationLookup` 側の関数数上限を超えないよう PR3 系の非同期補完開始処理を分離します。
    /// - Parameter action: 車両管理アクション。
    func handleWebSpecificationLookupAction(_ action: VehicleManagementAction) {
        switch action {
        case let .nhtsaVINLookupRequested(vin, currentProfile):
            startNHTSAVINLookup(vin: vin, currentProfile: currentProfile)
        case let .webPageURLSpecificationExtractionRequested(urlText, currentProfile):
            startWebPageURLSpecificationExtraction(urlText: urlText, currentProfile: currentProfile)
        case let .pastedTextSpecificationExtractionRequested(text, sourceURLText, currentProfile):
            startPastedTextSpecificationExtraction(
                text: text,
                sourceURLText: sourceURLText,
                currentProfile: currentProfile
            )
        default:
            break
        }
    }

    /// ユーザーの明示同意操作に基づき、17 桁 VIN を NHTSA vPIC へ照会するタスクを開始します。
    ///
    /// 責務: 事前に 17 桁 VIN 形式を検証し、正当な場合のみ `allowVINTransmission: true` でポートを実行します。
    private func startNHTSAVINLookup(vin: String, currentProfile: VehicleProfile?) {
        guard state.editingVehicle != nil,
              state.specificationLookup.isSheetPresented,
              let capturedEditingSessionID = state.editingSessionID else { return }
        cancelSpecificationLookupTasks()
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        guard let normalizedVIN = Self.normalizedValidVIN(vin) else {
            state.specificationLookup.phase = .idle
            state.specificationLookup.failureKey = "garage.spec_lookup.error.invalid_vin"
            return
        }
        let lookupPort = specificationLookupPort
        let capturedAccount = accountIdentifier
        let capturedGeneration = accountGeneration
        let query = VehicleSpecificationQuery(
            vin: normalizedVIN,
            locale: localeProvider(),
            allowVINTransmission: true
        )
        resetLookupProgress(for: .searchingNHTSAVIN)

        webSpecificationLookupTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let suggestions = try await lookupPort.lookupSpecifications(matching: query)
                self?.applyNHTSALookupSuccess(
                    suggestions,
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            } catch is CancellationError {
                return
            } catch {
                self?.applyWebLookupFailure(
                    key: Self.nhtsaFailureKey(for: error),
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            }
        }
    }

    /// ユーザーが貼付した HTTPS URL から Web テキストを取得し、諸元候補を構造化抽出します。
    ///
    /// 責務: URL の HTTPS 事前検証後に `webPageTextFetchPort` で取得し、検証済み `resolvedURL` を強制復元して抽出します。
    private func startWebPageURLSpecificationExtraction(urlText: String, currentProfile: VehicleProfile?) {
        guard state.editingVehicle != nil,
              state.specificationLookup.isSheetPresented,
              let capturedEditingSessionID = state.editingSessionID else { return }
        cancelSpecificationLookupTasks()
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        guard let validatedURL = Self.validatedOptionalSourceURL(from: urlText) else {
            state.specificationLookup.phase = .idle
            state.specificationLookup.failureKey = "garage.spec_lookup.error.invalid_web_url"
            return
        }
        let fetchPort = webPageTextFetchPort
        let extractionPort = specificationExtractionPort
        let capturedAccount = accountIdentifier
        let capturedGeneration = accountGeneration
        resetLookupProgress(for: .fetchingWebPage)

        webSpecificationLookupTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let fetched = try await fetchPort.fetchVisibleText(from: validatedURL)
                guard let resolvedURL = VehicleSpecificationLookupPresentation.validatedSourceURL(fetched.resolvedURL) else {
                    throw VehicleWebPageTextFetchError.ssrfBlocked
                }
                guard let extractionLocale = self?.prepareSpecificationExtractionPhase(
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                ) else {
                    return
                }
                try Task.checkCancellation()
                let suggestion = try await extractionPort.extractSpecification(
                    from: fetched.text,
                    sourceKind: .webText,
                    sourceURL: resolvedURL,
                    locale: extractionLocale
                )
                self?.applyWebExtractionSuccess(
                    suggestion,
                    enforcedSourceURL: resolvedURL,
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            } catch is CancellationError {
                return
            } catch {
                self?.applyWebLookupFailure(
                    key: Self.webLookupFailureKey(for: error),
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            }
        }
    }

    /// ユーザーが貼付した選択テキストから車両諸元候補を構造化抽出します。
    ///
    /// 責務: 空テキストを拒否し、任意 URL が有効な HTTPS の場合のみ `sourceURL` として強制復元します。
    private func startPastedTextSpecificationExtraction(
        text: String,
        sourceURLText: String?,
        currentProfile: VehicleProfile?
    ) {
        guard state.editingVehicle != nil,
              state.specificationLookup.isSheetPresented,
              let capturedEditingSessionID = state.editingSessionID else { return }
        cancelSpecificationLookupTasks()
        if let currentProfile {
            state.specificationLookup.targetDraftProfile = currentProfile
        }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else {
            state.specificationLookup.phase = .idle
            state.specificationLookup.failureKey = "garage.spec_lookup.error.pasted_text_empty"
            return
        }
        let resolvedSourceURL = Self.validatedOptionalSourceURL(from: sourceURLText)
        let extractionPort = specificationExtractionPort
        let capturedAccount = accountIdentifier
        let capturedGeneration = accountGeneration
        let extractionLocale = localeProvider()
        resetLookupProgress(for: .extractingSpecification)

        webSpecificationLookupTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                let suggestion = try await extractionPort.extractSpecification(
                    from: trimmedText,
                    sourceKind: .webText,
                    sourceURL: resolvedSourceURL,
                    locale: extractionLocale
                )
                self?.applyWebExtractionSuccess(
                    suggestion,
                    enforcedSourceURL: resolvedSourceURL,
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            } catch is CancellationError {
                return
            } catch {
                self?.applyWebLookupFailure(
                    key: "garage.spec_lookup.error.extraction_failed",
                    expectedAccount: capturedAccount,
                    expectedGeneration: capturedGeneration,
                    expectedEditingSessionID: capturedEditingSessionID
                )
            }
        }
    }

    /// 新しい非同期補完開始時に進行状態と前回結果を初期化します。
    ///
    /// 責務: 各開始経路で共通の初期状態リセットを一貫して実行します。
    private func resetLookupProgress(for phase: VehicleSpecificationLookupState.Phase) {
        state.specificationLookup.phase = phase
        state.specificationLookup.failureKey = nil
        state.specificationLookup.warningKey = nil
        state.specificationLookup.diffPreview = nil
        state.specificationLookup.suggestions = []
        state.specificationLookup.hasSearchedCatalog = false
        state.specificationLookup.hasSearchedNHTSA = false
    }

    /// NHTSA vPIC 照会の成功結果をセッション整合検証のうえ反映します。
    ///
    /// 責務: 候補 1 件時は即座に差分プレビューを構築し、ドラフト編集安全性を保ちます。
    private func applyNHTSALookupSuccess(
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
        state.specificationLookup.hasSearchedNHTSA = true
        if suggestions.count == 1,
           let baseline = state.specificationLookup.targetDraftProfile ?? state.editingVehicle {
            state.specificationLookup.diffPreview = VehicleSpecificationDiffPreview(
                currentProfile: baseline,
                suggestion: suggestions[0]
            )
        }
    }

    /// Web URL / 選択テキスト抽出結果を検証済み URL 強制復元付きで補完状態へ反映します。
    ///
    /// 責務: 有効候補がある場合は `enforcedSourceURL` を設定して差分プレビューを生成します。
    private func applyWebExtractionSuccess(
        _ suggestion: VehicleSpecificationSuggestion?,
        enforcedSourceURL: URL?,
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
        guard let suggestion else {
            state.specificationLookup.suggestions = []
            state.specificationLookup.failureKey = "garage.spec_lookup.error.web_no_fields"
            return
        }
        let enforced = suggestion.withEnforcedSourceURL(enforcedSourceURL)
        state.specificationLookup.suggestions = [enforced]
        if let baseline = state.specificationLookup.targetDraftProfile ?? state.editingVehicle {
            state.specificationLookup.diffPreview = VehicleSpecificationDiffPreview(
                currentProfile: baseline,
                suggestion: enforced
            )
        }
    }

    /// Web / NHTSA 補完失敗時に世代一致を検証した上で静的エラーキーのみ反映します。
    ///
    /// 責務: 生テキストや生 VIN を含まないローカライズキーのみ設定し、ドラフトを一切変更しません。
    private func applyWebLookupFailure(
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

    /// 17 桁 VIN（`I`/`O`/`Q` 除外）を検証して大文字正規化文字列を返します。
    ///
    /// 責務: 不正な VIN 文字列による不要な外部通信を抑止します。
    private static func normalizedValidVIN(_ rawVIN: String) -> String? {
        VehicleSpecificationVINValidation.normalizedValidVIN(rawVIN)
    }

    /// 任意 URL 文字列から UI・抽出境界で許可できる安全な HTTPS URL を取り出します。
    ///
    /// 責務: 空白トリムと HTTPS・認証情報なし・標準ポート検証を通過した場合のみ `URL` を返します。
    private static func validatedOptionalSourceURL(from rawURLText: String?) -> URL? {
        guard let trimmed = rawURLText?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let parsed = URL(string: trimmed) else {
            return nil
        }
        return VehicleSpecificationLookupPresentation.validatedSourceURL(parsed)
    }

    /// NHTSA 照会エラーを静的ローカライズキーへ変換します。
    ///
    /// 責務: 生 VIN や API 応答詳細を露出せず、原因に応じた案内キーを返します。
    private static func nhtsaFailureKey(for error: any Error) -> String {
        guard let lookupError = error as? VehicleSpecificationLookupError else {
            return "garage.spec_lookup.error.nhtsa_failed"
        }
        switch lookupError {
        case .invalidVINFormat:
            return "garage.spec_lookup.error.invalid_vin"
        case .noResultFound:
            return "garage.spec_lookup.error.nhtsa_not_found"
        case .externalLookupFailed:
            return "garage.spec_lookup.error.nhtsa_failed"
        }
    }

    /// Web 取得〜構造化抽出の例外を静的ローカライズキーへ変換します。
    ///
    /// 責務: `VehicleWebPageTextFetchError` は専用キーへ写像し、それ以外は汎用抽出失敗キーを返します。
    private static func webLookupFailureKey(for error: any Error) -> String {
        if let fetchError = error as? VehicleWebPageTextFetchError {
            return webFetchFailureKey(for: fetchError)
        }
        return "garage.spec_lookup.error.extraction_failed"
    }

    /// Web ページ取得エラーを静的ローカライズキーへ変換します。
    ///
    /// 責務: SSRF 拒否・`robots.txt`・Content-Type・サイズ超過・タイムアウトを個別キーへ写像します。
    private static func webFetchFailureKey(for error: VehicleWebPageTextFetchError) -> String {
        switch error {
        case .invalidURL:
            return "garage.spec_lookup.error.invalid_web_url"
        case .ssrfBlocked:
            return "garage.spec_lookup.error.web_ssrf_blocked"
        case .disallowedByRobotsTxt:
            return "garage.spec_lookup.error.web_robots_disallowed"
        case .robotsTxtUnavailable:
            return "garage.spec_lookup.error.web_robots_unavailable"
        case .unsupportedContentType:
            return "garage.spec_lookup.error.web_unsupported_content"
        case .responseTooLarge:
            return "garage.spec_lookup.error.web_too_large"
        case .timedOut:
            return "garage.spec_lookup.error.web_timeout"
        case .tooManyRedirects, .invalidRedirect, .httpStatusError,
             .unreadableTextEncoding, .networkFailed:
            return "garage.spec_lookup.error.web_fetch_failed"
        }
    }
}
