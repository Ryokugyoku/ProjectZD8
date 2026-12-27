import Foundation
import ZD8Domain

/// 単一セッションの Raw ログ・環境・位置標高から解析中間キャッシュを構築する純粋ヘルパーです。
nonisolated enum AnalysisSessionCacheBuilder {
    /// キャッシュ済みセッション要素の配列を開始時刻昇順で決定論的に整列します。
    ///
    /// 責務: 同時刻開始時はセッション ID の辞書順で安定化します。
    static func sortedCachedSessions(_ sessions: [AnalysisCachedSession]) -> [AnalysisCachedSession] {
        sessions.sorted { lhs, rhs in
            if lhs.session.startedAt != rhs.session.startedAt {
                return lhs.session.startedAt < rhs.session.startedAt
            }
            return lhs.session.id.rawValue.uuidString < rhs.session.id.rawValue.uuidString
        }
    }

    /// 単一セッションのデコード済み中間キャッシュ要素を構築します。
    ///
    /// 責務: `.experimental` および `.localCustom` の完全除外、同一セッション内同義指標重複排除、定義ダイジェスト計算を一貫実行します。
    static func makeCachedSession(
        session: ConnectionSession,
        rawEntries: [ConnectionSessionRawLogEntry],
        snapshot: DrivingEnvironmentSnapshot?,
        elevations: [SessionElevationSpeedSample],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        evaluator: OBDPIDFormulaEvaluator,
        metricPreferences: [String: OBDPIDRequest] = [:],
        metricPreferencesDigest: UInt64? = nil,
        requiredRequests: Set<OBDPIDRequest> = []
    ) -> AnalysisCachedSession {
        let observedRequests = Set(rawEntries.map(\.request))
        let verifiedObservedRequests = observedRequests.filter {
            isVerifiedOfficialOrCommunity(definitions[$0], request: $0)
        }
        let adoptedRequests = AnalysisWorkspaceDefinitionResolver.resolveSessionAdoptedRequests(
            for: verifiedObservedRequests,
            definitions: definitions,
            preferences: metricPreferences
        )
        let samples = rawEntries.compactMap { entry -> SessionTelemetrySampleInput? in
            guard adoptedRequests.contains(entry.request),
                  isVerifiedOfficialOrCommunity(definitions[entry.request], request: entry.request) else {
                return nil
            }
            return decodeSample(entry, definitions: definitions, evaluator: evaluator)
        }
        let series = AnalysisTelemetrySeries(samples: samples)
        let obdAmbientValues = series.values(for: OBDPIDRequest(service: 0x01, pid: 0x46))
        let obdAmbient = AnalysisTelemetrySeries.mean(of: obdAmbientValues)
        let envSummary = snapshot.map {
            AnalysisEnvironmentAggregator.summarize(snapshot: $0, obdAmbientCelsius: obdAmbient)
        }
        let electricalSamples = buildElectricalSamples(from: series)
        let milDistance = series.values(for: OBDPIDRequest(service: 0x01, pid: 0x21)).last
        let clearedDistance = series.values(for: OBDPIDRequest(service: 0x01, pid: 0x31)).last
        let defDigest = AnalysisWorkspaceDefinitionResolver.definitionDigest(
            for: observedRequests.union(requiredRequests),
            definitions: definitions
        )
        let prefDigest = metricPreferencesDigest
            ?? AnalysisWorkspaceDefinitionResolver.metricPreferencesDigest(preferenceMap: metricPreferences)
        let fingerprint = AnalysisSessionFingerprint(
            session: session,
            snapshot: snapshot,
            elevationSampleCount: elevations.count,
            definitionDigest: defDigest,
            metricPreferencesDigest: prefDigest
        )
        return AnalysisCachedSession(
            fingerprint: fingerprint,
            observedPIDRequests: observedRequests,
            session: session,
            telemetrySamples: samples,
            electricalSamples: electricalSamples,
            milOnDistanceKilometers: milDistance,
            distanceSinceCodesClearedKilometers: clearedDistance,
            elevationSpeedSamples: elevations,
            obdAmbientCelsius: obdAmbient,
            environmentSnapshot: snapshot,
            environmentSummary: envSummary
        )
    }

    /// 定義が存在する場合に検証済み・非廃止（旧互換 `21/17` 例外）・非 `.localCustom` であるかを判定します。
    ///
    /// 責務: P0 除外境界として `.experimental`・`.localCustom` および非旧互換の廃止定義をセッションキャッシュ生成から遮断します。
    private static func isVerifiedOfficialOrCommunity(
        _ definition: OBDPIDDefinition?,
        request: OBDPIDRequest
    ) -> Bool {
        guard let definition else { return true }
        let isLegacyATF = request == OBDPIDRequest(service: 0x21, pid: 0x17)
        let allowsStatus = !definition.isDeprecated || isLegacyATF
        return allowsStatus
            && definition.verificationStatus == .verified
            && definition.originKind != .localCustom
    }

    /// 1 件の Raw ログエントリを定義照合・数式評価済みの `SessionTelemetrySampleInput` へ変換します。
    ///
    /// 責務: 未定義・未復号・範囲外値の 0 埋めを防ぎつつ `canonicalMetricKey`・`verificationStatus`・`originKind` を保持します。
    private static func decodeSample(
        _ entry: ConnectionSessionRawLogEntry,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        evaluator: OBDPIDFormulaEvaluator
    ) -> SessionTelemetrySampleInput {
        let request = entry.request
        guard let definition = definitions[request] else {
            return SessionTelemetrySampleInput(
                sequence: entry.sequence,
                observedAt: entry.observedAt,
                request: request,
                value: nil,
                isDecodable: false
            )
        }
        guard definition.isDecodable else {
            return SessionTelemetrySampleInput(
                sequence: entry.sequence,
                observedAt: entry.observedAt,
                request: request,
                nameKey: definition.nameKey,
                value: nil,
                unit: definition.unit,
                vehicleModelCode: definition.vehicleModelCode,
                minimumValue: definition.minimumValue,
                maximumValue: definition.maximumValue,
                canonicalMetricKey: definition.canonicalMetricKey,
                verificationStatus: definition.verificationStatus,
                isDecodable: false,
                originKind: definition.originKind
            )
        }
        let decoded = try? evaluator.evaluate(definition, bytes: entry.payload)
        return SessionTelemetrySampleInput(
            sequence: entry.sequence,
            observedAt: entry.observedAt,
            request: request,
            nameKey: definition.nameKey,
            value: decoded,
            unit: definition.unit,
            vehicleModelCode: definition.vehicleModelCode,
            minimumValue: definition.minimumValue,
            maximumValue: definition.maximumValue,
            canonicalMetricKey: definition.canonicalMetricKey,
            verificationStatus: definition.verificationStatus,
            isDecodable: true,
            originKind: definition.originKind
        )
    }

    /// 整列済みテレメトリ索引から電装・ヘルス解析用のサンプル列を構築します。
    ///
    /// 責務: `01/42` 電圧観測時刻を軸に回転数・車速・水温・外気温の近接値を結合します。
    private static func buildElectricalSamples(
        from series: AnalysisTelemetrySeries
    ) -> [ElectricalHealthSample] {
        let voltageSamples = series.samples(for: OBDPIDRequest(service: 0x01, pid: 0x42))
        let rpmReq = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let speedReq = OBDPIDRequest(service: 0x01, pid: 0x0D)
        let coolantReq = OBDPIDRequest(service: 0x01, pid: 0x05)
        let ambientReq = OBDPIDRequest(service: 0x01, pid: 0x46)
        return voltageSamples.map { sample in
            ElectricalHealthSample(
                observedAt: sample.observedAt,
                controlModuleVoltageVolts: sample.value,
                engineSpeedRPM: series.nearestValue(for: rpmReq, around: sample.observedAt),
                vehicleSpeedKilometersPerHour: series.nearestValue(for: speedReq, around: sample.observedAt),
                coolantTemperatureCelsius: series.nearestValue(for: coolantReq, around: sample.observedAt),
                ambientTemperatureCelsius: series.nearestValue(for: ambientReq, around: sample.observedAt)
            )
        }
    }
}
