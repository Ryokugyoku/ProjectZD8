#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// `FoundationModels` SDK 呼び出しだけを隔離し、単体テスト時の差し替えを可能にする内部クライアント契約です。
nonisolated protocol FoundationModelsNarrativeClient: Sendable {
    /// 現在の `SystemLanguageModel` の利用可否状態を返します。
    var availability: SystemLanguageModel.Availability { get }

    /// 指定したロケールをオンデバイスモデルがサポートしているかを確認します。
    ///
    /// 責務: `SystemLanguageModel.default.supportsLocale(_:)` 相当の判定結果を返します。
    /// - Parameter locale: 確認対象のロケール。
    /// - Returns: サポート対象であれば `true`。
    func supportsLocale(_ locale: Locale) -> Bool

    /// 制約指示文とプロンプトから構造化サマリーを生成します。
    ///
    /// 責務: 1 回の要求ごとに独立したセッションで応答を生成し、構造化コンテンツを返します。
    /// - Parameters:
    ///   - instructions: モデルへ与える禁止事項・出力方針。
    ///   - prompt: 安全化された観察データの文字列表現。
    /// - Returns: 生成された構造化サマリー。
    /// - Throws: `LanguageModelSession.GenerationError` または `CancellationError` 等。
    func respond(instructions: String, prompt: String) async throws -> GenerableSessionNarrative
}
#endif
