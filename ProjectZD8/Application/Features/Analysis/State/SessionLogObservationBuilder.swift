import Foundation
import ZD8Domain

/// タイムライン解析サンプルから Layer 1 観察結果および PII を遮断した Layer 2 AI 要約入力を構築するビルダーです。
nonisolated enum SessionLogObservationBuilder {
    /// 未登録車両時に使用する一般分類のフォールバック文字列です。
    private static let unregisteredVehicleLabel = "車両区分未登録"

    /// デコード済み時系列サンプル配列を `SessionTelemetrySampleInput` 配列へ変換します。
    ///
    /// 責務: `.experimental`・`.localCustom` を除外し、`originKind`・値域・`isDecodable` を引き継いで観察入力を構築します。
    /// - Parameters:
    ///   - timeline: デコード済み時系列サンプル配列。
    ///   - definitions: Service/PID で索引化した PID 定義マップ。
    ///   - metricPreferences: 車両ごとの同義指標手動採用設定マップ。
    /// - Returns: `SessionTelemetryObservationPolicy` へ投入する入力サンプル配列。
    static func makeSampleInputs(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:],
        metricPreferences: [String: OBDPIDRequest] = [:]
    ) -> [SessionTelemetrySampleInput] {
        let verifiedTimeline = timeline.filter { sample in
            isVerifiedOfficialOrCommunity(sample: sample, definition: definitions[sample.request])
        }
        let adoptedRequests = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: Set(verifiedTimeline.map(\.request)),
            definitions: definitionsForResolution(from: verifiedTimeline, base: definitions),
            preferences: metricPreferences
        )
        return verifiedTimeline.compactMap { sample in
            let request = sample.request
            guard adoptedRequests.contains(request) else { return nil }
            let definition = definitions[request]
            let isDecodable = resolveIsDecodable(sample: sample, definition: definition)
            let verificationStatus = sample.verificationStatus ?? definition?.verificationStatus ?? .verified
            let originKind = sample.originKind ?? definition?.originKind ?? .officialAdmin
            return SessionTelemetrySampleInput(
                sequence: sample.sequence,
                observedAt: sample.observedAt,
                request: request,
                nameKey: sample.nameKey ?? definition?.nameKey,
                value: sample.value,
                unit: sample.unit ?? definition?.unit,
                vehicleModelCode: sample.vehicleModelCode ?? definition?.vehicleModelCode,
                minimumValue: definition?.minimumValue,
                maximumValue: definition?.maximumValue,
                canonicalMetricKey: sample.canonicalMetricKey ?? definition?.canonicalMetricKey,
                verificationStatus: verificationStatus,
                isDecodable: isDecodable,
                originKind: originKind
            )
        }
    }

    /// タイムラインとセッション文脈から単一セッションの決定論的 5 系統観察結果を構築します。
    ///
    /// 責務: 値域検証・走行距離・中断状態・安全な環境要約を統合し、`SessionTelemetryObservationPolicy` で決定論的観察を生成します。
    /// - Parameters:
    ///   - timeline: デコード済み時系列サンプル配列。
    ///   - definitions: Service/PID で索引化した PID 定義マップ。
    ///   - session: 対象の接続セッション概要（任意）。
    ///   - estimatedDistanceKilometers: 記録距離が存在しない場合の推定走行距離（km）。
    ///   - environmentSnapshot: 対象の走行環境スナップショット（任意）。
    ///   - environmentSummary: 事前構築済みの安全環境要約（指定時は `environmentSnapshot` より優先）。
    ///   - policy: 適用する単一セッション観察ポリシー。
    /// - Returns: 単一セッションの決定論的観察結果。
    static func buildObservation(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:],
        metricPreferences: [String: OBDPIDRequest] = [:],
        session: ConnectionSession? = nil,
        estimatedDistanceKilometers: Double? = nil,
        environmentSnapshot: DrivingEnvironmentSnapshot? = nil,
        environmentSummary: SessionTelemetryEnvironmentSummary? = nil,
        policy: SessionTelemetryObservationPolicy = SessionTelemetryObservationPolicy()
    ) -> SessionTelemetryObservation {
        let samples = makeSampleInputs(
            from: timeline,
            definitions: definitions,
            metricPreferences: metricPreferences
        )
        let startedAt = session?.startedAt ?? timeline.map(\.observedAt).min() ?? Date(timeIntervalSince1970: 0)
        let distanceKilometers = session?.recordedDistanceKilometers ?? estimatedDistanceKilometers
        let isInterrupted = session?.status == .interrupted
        return policy.observe(
            samples: samples,
            sessionID: session?.id,
            startedAt: startedAt,
            endedAt: session?.endedAt,
            distanceKilometers: distanceKilometers,
            isInterrupted: isInterrupted,
            environmentSnapshot: environmentSnapshot,
            environmentSummary: environmentSummary
        )
    }

    /// 決定論的観察結果・車両区分・安全環境要約から PII を完全に遮断した AI サマリー入力を構築します。
    ///
    /// 責務: 車名・VIN・型式・自由記述メモ・生 GPS 座標・地名を除外し、一般車両分類・統計・注目イベント・気象数値要約のみを組み立てます。
    /// - Parameters:
    ///   - observation: Layer 1 で構築された単一セッション観察結果。
    ///   - vehicleProfile: 登録車両プロフィール（`powertrain` と `energySources` のみ参照します）。
    ///   - environmentSummary: 任意の環境要約上書き（未指定時は `observation.environmentSummary` を使用）。
    /// - Returns: `SessionAnalysisNarrativePort` へ渡す安全な入力 DTO。
    static func makeNarrativeInput(
        from observation: SessionTelemetryObservation,
        vehicleProfile: VehicleProfile? = nil,
        environmentSummary: SessionTelemetryEnvironmentSummary? = nil
    ) -> SessionAnalysisNarrativeInput {
        let vehicleLabel = makeVehicleClassificationLabel(for: vehicleProfile)
        let durationMinutes = Int((max(0, observation.durationSeconds) / 60.0).rounded())
        let coverageSummary = NarrativeCoverageSummary(coverage: observation.coverage)
        let systemFacts = observation.systemObservations.flatMap { systemObservation in
            systemObservation.primaryMetrics.map { metric in
                NarrativeSystemFact(
                    system: metric.system,
                    pidLabel: metric.nameKey,
                    unit: metric.unit,
                    median: metric.statistics.median,
                    p95: metric.statistics.p95,
                    maximum: metric.statistics.maximum,
                    deviationDirection: nil
                )
            }
        }
        let highlightEvents = observation.highlightEvents.map { event in
            NarrativeHighlightFact(
                eventID: event.id,
                observedAt: event.observedAt,
                label: event.eventKind.localizationKey,
                value: event.evidenceValue,
                unit: event.unit
            )
        }
        let resolvedEnvironment = environmentSummary ?? observation.environmentSummary
        let environmentHeadline = resolvedEnvironment.map { NarrativeEnvironmentHeadline(summary: $0) }
        return SessionAnalysisNarrativeInput(
            vehicleClassificationLabel: vehicleLabel,
            drivingTypeKey: observation.drivingType.localizationKey,
            durationMinutes: durationMinutes,
            distanceKilometers: observation.distanceKilometers,
            coverageSummary: coverageSummary,
            systemFacts: systemFacts,
            highlightEvents: highlightEvents,
            environmentHeadline: environmentHeadline
        )
    }

    /// タイムラインサンプルと PID 定義からデコード可能フラグを解決します。
    ///
    /// 責務: 未定義・数式未設定・ペイロード不正（定義不在時含む）を `false` とし、定義不在かつ未デコードでない正常サンプルのみ値の有無と定義で判定します。
    private static func resolveIsDecodable(
        sample: SessionLogAnalysisState.TimelineSample,
        definition: OBDPIDDefinition?
    ) -> Bool {
        switch sample.decodingFailure {
        case .missingDefinition, .unavailableFormula:
            return false
        case .invalidPayload:
            return definition?.isDecodable ?? false
        case .none:
            return definition?.isDecodable ?? (sample.value != nil)
        }
    }

    /// サンプルおよび PID 定義が検証済み・非廃止かつ端末独自定義（`.localCustom`）以外であるかを判定します。
    ///
    /// 責務: `.experimental`・`.localCustom`・廃止定義が観察統計・注目イベント・AI サマリー入力へ混入しないよう遮断します。
    private static func isVerifiedOfficialOrCommunity(
        sample: SessionLogAnalysisState.TimelineSample,
        definition: OBDPIDDefinition?
    ) -> Bool {
        let sampleStatus = sample.verificationStatus ?? definition?.verificationStatus ?? .verified
        let definitionStatus = definition?.verificationStatus ?? .verified
        let sampleOrigin = sample.originKind ?? definition?.originKind ?? .officialAdmin
        let definitionOrigin = definition?.originKind ?? .officialAdmin
        let isNotDeprecated = !(definition?.isDeprecated ?? false)
        return sampleStatus == .verified
            && definitionStatus == .verified
            && sampleOrigin != .localCustom
            && definitionOrigin != .localCustom
            && isNotDeprecated
    }

    /// タイムラインサンプルの `canonicalMetricKey` を補完した重複解決用定義辞書を構築します。
    ///
    /// 責務: `definitions` 未指定のテストや単体呼出でも `originKind` を引き継いで同義指標の重複排除ができるようにします。
    private static func definitionsForResolution(
        from timeline: [SessionLogAnalysisState.TimelineSample],
        base: [OBDPIDRequest: OBDPIDDefinition]
    ) -> [OBDPIDRequest: OBDPIDDefinition] {
        var resolved = base
        for sample in timeline where resolved[sample.request] == nil {
            guard let metricKey = sample.canonicalMetricKey else { continue }
            resolved[sample.request] = OBDPIDDefinition(
                service: sample.service,
                pid: sample.pid,
                header: sample.header,
                vehicleModelCode: sample.vehicleModelCode,
                canonicalMetricKey: metricKey,
                nameKey: sample.nameKey ?? "",
                requiredByteCount: nil,
                formula: nil,
                unit: sample.unit ?? "",
                minimumValue: nil,
                maximumValue: nil,
                verificationStatus: sample.verificationStatus ?? .verified,
                masterSource: sample.masterSource ?? .bundled,
                sourceURI: "local://timeline",
                revision: sample.appliedDefinitionRevision ?? 1,
                originKind: sample.originKind ?? .officialAdmin
            )
        }
        return resolved
    }

    /// 車両プロフィールの動力構成・エネルギー源のみから一般車両分類ラベルを生成します。
    ///
    /// 責務: 名称・型式・VIN・自由記述メモ・ID を一切参照せず、`SessionAnalysisNarrativeInput.makeVehicleClassificationLabel` を再利用します。
    private static func makeVehicleClassificationLabel(for vehicleProfile: VehicleProfile?) -> String {
        guard let vehicleProfile else {
            return unregisteredVehicleLabel
        }
        return SessionAnalysisNarrativeInput.makeVehicleClassificationLabel(
            powertrain: vehicleProfile.powertrain,
            energySources: vehicleProfile.energySources
        )
    }
}
