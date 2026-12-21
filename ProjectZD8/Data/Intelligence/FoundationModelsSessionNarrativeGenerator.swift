import Foundation
#if canImport(FoundationModels)
import FoundationModels
import ZD8Domain
#endif

/// Apple `FoundationModels` を用いて決定論的観察結果から安全な自然言語サマリーを生成するアダプターです。
nonisolated struct FoundationModelsSessionNarrativeGenerator: SessionAnalysisNarrativePort {
    /// 出力禁止表現を検査する安全性バリデータです。
    private let safetyValidator: SessionAnalysisSafetyValidator
    /// 生成完了日時を提供するクロージャです。
    private let nowProvider: @Sendable () -> Date
    /// ロケール対応判定に使用するロケール提供クロージャです。
    private let localeProvider: @Sendable () -> Locale

    #if canImport(FoundationModels)
    /// `FoundationModels` SDK 呼び出しを担当するクライアント境界です。
    private let client: any FoundationModelsNarrativeClient

    /// 実機 `SystemLanguageModel.default` を使用するジェネレータを生成します。
    ///
    /// 責務: 本番環境向けの `LiveFoundationModelsNarrativeClient` と安全性バリデータを組み合わせて初期化します。
    /// - Parameters:
    ///   - safetyValidator: 禁止表現検査バリデータ。
    ///   - nowProvider: 生成日時プロバイダ。
    ///   - localeProvider: ロケールプロバイダ。
    init(
        safetyValidator: SessionAnalysisSafetyValidator = .init(),
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        localeProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent }
    ) {
        self.init(
            client: LiveFoundationModelsNarrativeClient(),
            safetyValidator: safetyValidator,
            nowProvider: nowProvider,
            localeProvider: localeProvider
        )
    }

    /// 任意の内部クライアントを注入してジェネレータを生成します（単体テスト用）。
    ///
    /// 責務: Apple Intelligence 非対応環境でも可用性分岐・エラー変換・時刻復元・安全性拒否を検証できる境界を提供します。
    /// - Parameters:
    ///   - client: 差し替え可能な `FoundationModelsNarrativeClient`。
    ///   - safetyValidator: 禁止表現検査バリデータ。
    ///   - nowProvider: 生成日時プロバイダ。
    ///   - localeProvider: ロケールプロバイダ。
    init(
        client: any FoundationModelsNarrativeClient,
        safetyValidator: SessionAnalysisSafetyValidator = .init(),
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        localeProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent }
    ) {
        self.client = client
        self.safetyValidator = safetyValidator
        self.nowProvider = nowProvider
        self.localeProvider = localeProvider
    }
    #else
    /// `FoundationModels` 非対応 SDK 向けのフォールバックジェネレータを生成します。
    ///
    /// 責務: 非対応 SDK ビルド時も同一シグネチャで初期化できるようにします。
    init(
        safetyValidator: SessionAnalysisSafetyValidator = .init(),
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        localeProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent }
    ) {
        self.safetyValidator = safetyValidator
        self.nowProvider = nowProvider
        self.localeProvider = localeProvider
    }
    #endif

    /// 単一セッションの観察入力から安全な AI サマリーを生成します。
    ///
    /// 責務: 可用性・ロケール確認、構造化生成、実在 `eventID` 限定＆元時刻還元、`SessionAnalysisSafetyValidator` 検証を実行します。
    /// - Parameter input: PII を遮断した単一セッション観察入力。
    /// - Returns: 生成済みサマリー、または明示的な非利用理由。
    func generateSessionNarrative(from input: SessionAnalysisNarrativeInput) async -> SessionAnalysisNarrativeResult {
        let locale = localeProvider()
        let instructions = FoundationModelsNarrativePromptBuilder.makeInstructions(
            for: locale,
            allowJumpSuggestions: !input.highlightEvents.isEmpty
        )
        let prompt = FoundationModelsNarrativePromptBuilder.makeSessionPrompt(from: input)
        return await generateNarrative(
            instructions: instructions,
            prompt: prompt,
            highlightEvents: input.highlightEvents
        )
    }

    /// 車両横断コンディション総括入力から安全な AI サマリーを生成します。
    ///
    /// 責務: 可用性・ロケール確認、構造化生成、`jumpSuggestions` 空配列化、`SessionAnalysisSafetyValidator` 検証を実行します。
    /// - Parameter input: PII と自由記述を遮断した車両横断観察入力。
    /// - Returns: 生成済みサマリー、または明示的な非利用理由。
    func generateVehicleNarrative(from input: VehicleConditionNarrativeInput) async -> SessionAnalysisNarrativeResult {
        let locale = localeProvider()
        let instructions = FoundationModelsNarrativePromptBuilder.makeInstructions(
            for: locale,
            allowJumpSuggestions: false
        )
        let prompt = FoundationModelsNarrativePromptBuilder.makeVehiclePrompt(from: input)
        return await generateNarrative(
            instructions: instructions,
            prompt: prompt,
            highlightEvents: []
        )
    }

    /// 共通の生成・エラー写像・後検証フローを実行します。
    ///
    /// 責務: キャンセル確認、モデル可用性事前判定、生成エラー変換、安全性検証およびイベント時刻還元を一貫適用します。
    private func generateNarrative(
        instructions: String,
        prompt: String,
        highlightEvents: [NarrativeHighlightFact]
    ) async -> SessionAnalysisNarrativeResult {
        if Task.isCancelled {
            return .unavailable(.cancelled)
        }
        #if canImport(FoundationModels)
        if let unavailableReason = preflightUnavailableReason() {
            return .unavailable(unavailableReason)
        }
        guard let generatedResult = await invokeClient(instructions: instructions, prompt: prompt) else {
            return .unavailable(.generationFailed)
        }
        switch generatedResult {
        case let .failure(reason):
            return .unavailable(reason)
        case let .success(generated):
            guard let narrative = validateAndSanitize(generated, highlightEvents: highlightEvents) else {
                return .unavailable(.generationFailed)
            }
            return .available(narrative)
        }
        #else
        return .unavailable(.unsupportedHardware)
        #endif
    }

    #if canImport(FoundationModels)
    /// モデル生成呼び出しの内部結果です。
    private enum ClientInvocationOutcome {
        case success(GenerableSessionNarrative)
        case failure(SessionAnalysisNarrativeUnavailableReason)
    }

    /// `SystemLanguageModel.default.availability` と `supportsLocale(_:)` を事前判定します。
    ///
    /// 責務: 利用不可時は理由に応じた `SessionAnalysisNarrativeUnavailableReason` を返し、生成実行をスキップします。
    private func preflightUnavailableReason() -> SessionAnalysisNarrativeUnavailableReason? {
        switch client.availability {
        case .available:
            return client.supportsLocale(localeProvider()) ? nil : .generationFailed
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceDisabled
        case .unavailable(.deviceNotEligible):
            return .unsupportedHardware
        case .unavailable(.modelNotReady):
            return .modelNotReady
        @unknown default:
            return .unsupportedHardware
        }
    }

    /// クライアントを呼び出し、例外を明示的な理由へ変換します。
    ///
    /// 責務: `CancellationError` を `.cancelled` として透過し、`GenerationError` 全ケースを安全に写像します。
    private func invokeClient(instructions: String, prompt: String) async -> ClientInvocationOutcome? {
        do {
            try Task.checkCancellation()
            let content = try await client.respond(instructions: instructions, prompt: prompt)
            try Task.checkCancellation()
            return .success(content)
        } catch is CancellationError {
            return .failure(.cancelled)
        } catch let error as LanguageModelSession.GenerationError {
            return .failure(mapGenerationError(error))
        } catch {
            return .failure(Task.isCancelled ? .cancelled : .generationFailed)
        }
    }

    /// `LanguageModelSession.GenerationError` の全ケースを `SessionAnalysisNarrativeUnavailableReason` へ変換します。
    ///
    /// 責務: モデル資産未準備と生成エラーを区別してフォールバック理由を確定します。
    private func mapGenerationError(
        _ error: LanguageModelSession.GenerationError
    ) -> SessionAnalysisNarrativeUnavailableReason {
        switch error {
        case .assetsUnavailable:
            return .modelNotReady
        case .guardrailViolation,
             .exceededContextWindowSize,
             .rateLimited,
             .concurrentRequests,
             .decodingFailure,
             .refusal,
             .unsupportedLanguageOrLocale,
             .unsupportedGuide:
            return .generationFailed
        @unknown default:
            return .generationFailed
        }
    }

    /// 生成結果をサニタイズし、`eventID` 整合と禁止表現バリデーションを行います。
    ///
    /// 責務: 架空 `eventID` の破棄・実測時刻への強制上書き・禁止語句検査を通過した場合のみ確定値を返します。
    private func validateAndSanitize(
        _ generated: GenerableSessionNarrative,
        highlightEvents: [NarrativeHighlightFact]
    ) -> SessionAnalysisNarrative? {
        let headline = generated.headline.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = generated.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        let behaviorNote = generated.drivingBehaviorNote.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !headline.isEmpty, !summary.isEmpty else {
            return nil
        }

        let viewpoints = generated.attentionViewpoints
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let suggestions = sanitizeJumpSuggestions(
            generated.jumpSuggestions,
            highlightEvents: highlightEvents
        )

        let textsToValidate = [headline, summary, behaviorNote]
            + viewpoints
            + suggestions.flatMap { [$0.title, $0.detail] }
        guard safetyValidator.validateAll(textsToValidate).isValid else {
            return nil
        }

        return SessionAnalysisNarrative(
            headline: headline,
            summary: summary,
            drivingBehaviorNote: behaviorNote,
            attentionViewpoints: viewpoints,
            jumpSuggestions: suggestions,
            generatedAt: nowProvider()
        )
    }

    /// 入力に実在する `eventID` のみを残し、`observedAt` を Layer 1 の実時刻で上書き還元します。
    ///
    /// 責務: モデルが創作した架空イベント ID や重複 ID を排除し、ワンタップ遷移先の時刻正確性を保証します。
    private func sanitizeJumpSuggestions(
        _ candidates: [GenerableJumpSuggestion],
        highlightEvents: [NarrativeHighlightFact]
    ) -> [NarrativeJumpSuggestion] {
        guard !highlightEvents.isEmpty else {
            return []
        }
        let factByID = Dictionary(
            highlightEvents.map { ($0.eventID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var seenIDs: Set<String> = []
        var sanitized: [NarrativeJumpSuggestion] = []
        for candidate in candidates {
            let trimmedID = candidate.eventID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let fact = factByID[trimmedID], seenIDs.insert(trimmedID).inserted else {
                continue
            }
            let rawTitle = candidate.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedTitle = rawTitle.isEmpty ? fact.label : rawTitle
            let resolvedDetail = candidate.detail.trimmingCharacters(in: .whitespacesAndNewlines)
            sanitized.append(
                NarrativeJumpSuggestion(
                    eventID: fact.eventID,
                    observedAt: fact.observedAt,
                    title: resolvedTitle,
                    detail: resolvedDetail
                )
            )
        }
        return sanitized
    }
    #endif
}
