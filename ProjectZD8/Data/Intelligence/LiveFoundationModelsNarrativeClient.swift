#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// `SystemLanguageModel.default` とローカル `LanguageModelSession` を直接呼び出す本番クライアントです。
nonisolated struct LiveFoundationModelsNarrativeClient: FoundationModelsNarrativeClient {
    /// 本番クライアントを生成します。
    ///
    /// 責務: `FoundationModels` SDK への薄い呼び出し実装を初期化します。
    init() {}

    /// 現在の `SystemLanguageModel.default.availability` を返します。
    var availability: SystemLanguageModel.Availability {
        SystemLanguageModel.default.availability
    }

    /// 指定ロケールがオンデバイスモデルでサポートされているかを返します。
    ///
    /// 責務: `SystemLanguageModel.default.supportsLocale(_:)` を呼び出して対応可否を返します。
    /// - Parameter locale: 確認対象のロケール。
    /// - Returns: サポートされていれば `true`。
    func supportsLocale(_ locale: Locale) -> Bool {
        SystemLanguageModel.default.supportsLocale(locale)
    }

    /// 呼び出しごとにローカルの `LanguageModelSession` を生成して応答を取得します。
    ///
    /// 責務: セッションをプロパティ保持・共有せず、1 回の呼び出しごとに新しい `LanguageModelSession` を構築して生成します。
    /// - Parameters:
    ///   - instructions: モデルへ与える安全制約指示文。
    ///   - prompt: 観察データの文字列表現。
    /// - Returns: 生成された `@Generable` 構造化サマリー。
    /// - Throws: `LanguageModelSession.GenerationError` または `CancellationError`。
    func respond(instructions: String, prompt: String) async throws -> GenerableSessionNarrative {
        let session = LanguageModelSession(instructions: instructions)
        let response = try await session.respond(to: prompt, generating: GenerableSessionNarrative.self)
        return response.content
    }
}
#endif
