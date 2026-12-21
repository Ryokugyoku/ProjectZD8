import Foundation
import ZD8Domain
import os
#if canImport(FoundationModels)
import FoundationModels
#endif
@testable import ProjectZD8

/// `FoundationModelsSessionNarrativeGeneratorTests` で使用する汎用エラー型です。
nonisolated struct FoundationModelsNarrativeStubError: Error {}

/// `FoundationModelsSessionNarrativeGeneratorTests` 向けの共有入力フィクスチャを提供します。
nonisolated enum FoundationModelsNarrativeFixtures {
    static let defaultCoverage = NarrativeCoverageSummary(
        systems: [
            .init(system: .thermalManagement, observedPIDCount: 2, baselineExpectedPIDCount: 3, totalSampleCount: 12, status: .partial),
            .init(system: .drivetrainLoadThrottle, observedPIDCount: 3, baselineExpectedPIDCount: 3, totalSampleCount: 30, status: .sufficient)
        ],
        observedPIDCount: 5,
        baselineExpectedPIDCount: 6,
        overallStatus: .partial
    )

    /// 単一セッション AI サマリー入力のテストフィクスチャを構築します。
    ///
    /// 責務: 注目イベント・統計・環境要約を差し替え可能な `SessionAnalysisNarrativeInput` を提供します。
    static func makeSessionInput(
        highlightEvents: [NarrativeHighlightFact] = [],
        systemFacts: [NarrativeSystemFact] = [],
        environment: NarrativeEnvironmentHeadline? = nil,
        distanceKilometers: Double? = 10.0
    ) -> SessionAnalysisNarrativeInput {
        SessionAnalysisNarrativeInput(
            vehicleClassificationLabel: "内燃機関車両（ハイオクガソリン）", drivingTypeKey: "analysis.driving_type.highwayCruising",
            durationMinutes: 25, distanceKilometers: distanceKilometers, coverageSummary: defaultCoverage,
            systemFacts: systemFacts, highlightEvents: highlightEvents, environmentHeadline: environment
        )
    }

    /// 車両総括 AI サマリー入力のテストフィクスチャを構築します。
    ///
    /// 責務: 系統トレンド・環境要約・整備参考を差し替え可能な `VehicleConditionNarrativeInput` を提供します。
    static func makeVehicleInput(
        systemTrends: [NarrativeSystemTrend] = [],
        environment: NarrativeEnvironmentHeadline? = nil,
        maintenanceEvents: [NarrativeMaintenanceSummary] = [],
        overallChangeScore: Double? = 0.25
    ) -> VehicleConditionNarrativeInput {
        VehicleConditionNarrativeInput(
            vehicleClassificationLabel: "ハイブリッド車両（レギュラーガソリン・電力）", environmentFilter: .all,
            evaluatedSessionCount: 5, locallyMissingSessionCount: 1, coverageSummary: defaultCoverage,
            systemTrends: systemTrends, environmentHeadline: environment, recentMaintenanceEvents: maintenanceEvents,
            overallChangeScore: overallChangeScore, overallPersistence: .singleSession, dataConfidence: 0.85
        )
    }
}

#if canImport(FoundationModels)
/// `FoundationModelsNarrativeClient` 呼び出しの記録と任意応答・エラー注入を行うテストモックです。
nonisolated final class MockNarrativeClient: FoundationModelsNarrativeClient, @unchecked Sendable {
    nonisolated struct CapturedCall: Equatable, Sendable { let instructions: String; let prompt: String }
    private nonisolated struct State: Sendable {
        var availability: SystemLanguageModel.Availability
        var supportedLocales: Set<String>
        var respondHandler: @Sendable (String, String) async throws -> GenerableSessionNarrative
        var capturedCalls: [CapturedCall] = []
    }

    private let state: OSAllocatedUnfairLock<State>

    /// モッククライアントを初期化します。
    ///
    /// 責務: 可用性・対応ロケール・応答クロージャをロック管理下に固定します。
    init(
        availability: SystemLanguageModel.Availability,
        supportedLocales: Set<String>,
        respondHandler: @escaping @Sendable (String, String) async throws -> GenerableSessionNarrative
    ) {
        let initial = State(availability: availability, supportedLocales: supportedLocales, respondHandler: respondHandler)
        self.state = OSAllocatedUnfairLock(initialState: initial)
    }

    var availability: SystemLanguageModel.Availability { state.withLock { $0.availability } }
    var capturedCalls: [CapturedCall] { state.withLock { $0.capturedCalls } }

    /// 指定ロケールがモックの対応リストに含まれるかを返します。
    ///
    /// 責務: `SystemLanguageModel.default.supportsLocale(_:)` 相当の境界判定を再現します。
    func supportsLocale(_ locale: Locale) -> Bool {
        state.withLock { $0.supportedLocales.contains(locale.identifier) }
    }

    /// 呼び出し引数を記録し、テスト用に指定された応答またはエラーを返します。
    ///
    /// 責務: `instructions` と `prompt` を捕捉し、注入クロージャの結果を返却します。
    func respond(instructions: String, prompt: String) async throws -> GenerableSessionNarrative {
        let handler = state.withLock { state -> @Sendable (String, String) async throws -> GenerableSessionNarrative in
            state.capturedCalls.append(CapturedCall(instructions: instructions, prompt: prompt))
            return state.respondHandler
        }
        return try await handler(instructions, prompt)
    }
}
#endif
