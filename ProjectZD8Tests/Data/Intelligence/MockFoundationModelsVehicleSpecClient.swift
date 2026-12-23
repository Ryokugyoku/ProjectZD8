import Foundation
import os
@testable import ProjectZD8

/// `FoundationModelsVehicleSpecClient` の呼び出し記録と任意応答・エラー注入を行うテスト用モックです。
nonisolated final class MockFoundationModelsVehicleSpecClient: FoundationModelsVehicleSpecClient, @unchecked Sendable {
    /// モックが受け取った呼び出し引数の記録です。
    struct CapturedCall: Equatable, Sendable {
        let instructions: String
        let prompt: String
    }

    private struct State: Sendable {
        var availability: FoundationModelsVehicleSpecClientAvailability
        var supportedLocales: Set<String>
        var handler: @Sendable (String, String) async throws -> VehicleSpecificationExtractionOutput
        var calls: [CapturedCall] = []
    }

    private let state: OSAllocatedUnfairLock<State>

    /// モッククライアントを生成します。
    ///
    /// 責務: 可用性・サポートロケール・応答クロージャを排他制御下で保持します。
    init(
        availability: FoundationModelsVehicleSpecClientAvailability = .available,
        supportedLocales: Set<String> = ["ja_JP", "en_US"],
        handler: @escaping @Sendable (String, String) async throws -> VehicleSpecificationExtractionOutput
    ) {
        let initial = State(
            availability: availability,
            supportedLocales: supportedLocales,
            handler: handler
        )
        self.state = OSAllocatedUnfairLock(initialState: initial)
    }

    /// 設定されたモデル利用可否状態を返します。
    var availability: FoundationModelsVehicleSpecClientAvailability {
        state.withLock { $0.availability }
    }

    /// 記録された呼び出し履歴を返します。
    var capturedCalls: [CapturedCall] {
        state.withLock { $0.calls }
    }

    /// ロケールがモックのサポート集合に含まれるか判定します。
    ///
    /// 責務: サポート対象ロケールの境界テストを可能にします。
    func supportsLocale(_ locale: Locale) -> Bool {
        state.withLock { $0.supportedLocales.contains(locale.identifier) }
    }

    /// 呼び出し引数を記録して注入クロージャを実行します。
    ///
    /// 責務: `instructions` と `prompt` の検証および成功/失敗応答の注入を行います。
    func extractSpecification(
        instructions: String,
        prompt: String
    ) async throws -> VehicleSpecificationExtractionOutput {
        let handler = state.withLock { state -> @Sendable (String, String) async throws -> VehicleSpecificationExtractionOutput in
            state.calls.append(CapturedCall(instructions: instructions, prompt: prompt))
            return state.handler
        }
        return try await handler(instructions, prompt)
    }
}
