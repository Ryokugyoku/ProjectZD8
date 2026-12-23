#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// `SystemLanguageModel.default` と呼び出しごとの新規 `LanguageModelSession` を使う本番クライアントです。
nonisolated struct LiveFoundationModelsVehicleSpecClient: FoundationModelsVehicleSpecClient {
    /// 本番クライアントを生成します。
    ///
    /// 責務: `FoundationModels` SDK 呼び出し用のステートレスな境界実装を初期化します。
    init() {}

    /// 現在の `SystemLanguageModel.default.availability` を SDK 非依存状態へ変換して返します。
    var availability: FoundationModelsVehicleSpecClientAvailability {
        switch SystemLanguageModel.default.availability {
        case .available:
            return .available
        case .unavailable(.appleIntelligenceNotEnabled):
            return .appleIntelligenceNotEnabled
        case .unavailable(.deviceNotEligible):
            return .deviceNotEligible
        case .unavailable(.modelNotReady):
            return .modelNotReady
        @unknown default:
            return .unavailable
        }
    }

    /// 指定したロケールをオンデバイスモデルがサポートしているかを確認します。
    ///
    /// 責務: `SystemLanguageModel.default.supportsLocale(_:)` の結果を返します。
    /// - Parameter locale: 確認対象のロケール。
    /// - Returns: サポート対象であれば `true`。
    func supportsLocale(_ locale: Locale) -> Bool {
        SystemLanguageModel.default.supportsLocale(locale)
    }

    /// 呼び出しごとに独立したローカル `LanguageModelSession` を生成して車両諸元を抽出します。
    ///
    /// 責務: セッションを保持・再利用せず、都度新規セッションで構造化生成を実行して中間 DTO へ変換します。
    /// - Parameters:
    ///   - instructions: インジェクション防御指示を含むシステム指示文。
    ///   - prompt: デリミタで隔離された非 PII 入力テキスト。
    /// - Returns: 抽出された中間 DTO。
    /// - Throws: `FoundationModelsVehicleSpecClientError` または `CancellationError`。
    func extractSpecification(
        instructions: String,
        prompt: String
    ) async throws -> VehicleSpecificationExtractionOutput {
        try Task.checkCancellation()
        let session = LanguageModelSession(instructions: instructions)
        do {
            let response = try await session.respond(
                to: prompt,
                generating: GenerableVehicleSpecification.self
            )
            try Task.checkCancellation()
            return response.content.toExtractionOutput()
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as LanguageModelSession.GenerationError {
            throw mapError(error)
        } catch {
            throw Task.isCancelled ? CancellationError() : FoundationModelsVehicleSpecClientError.generationFailed
        }
    }

    /// `LanguageModelSession.GenerationError` を SDK 非依存エラーへ変換します。
    ///
    /// 責務: モデル資産未準備と生成失敗を区別して写像します。
    private func mapError(
        _ error: LanguageModelSession.GenerationError
    ) -> FoundationModelsVehicleSpecClientError {
        switch error {
        case .assetsUnavailable:
            return .assetsUnavailable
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
}
#endif
