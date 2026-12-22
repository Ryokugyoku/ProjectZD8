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
    /// 責務: 1 セッション分の Raw デコード・OBD 外気温・環境要約・電装サンプルを組み立てます。
    static func makeCachedSession(
        session: ConnectionSession,
        rawEntries: [ConnectionSessionRawLogEntry],
        snapshot: DrivingEnvironmentSnapshot?,
        elevations: [SessionElevationSpeedSample],
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        evaluator: OBDPIDFormulaEvaluator
    ) -> AnalysisCachedSession {
        let samples = rawEntries.map { decodeSample($0, definitions: definitions, evaluator: evaluator) }
        let series = AnalysisTelemetrySeries(samples: samples)
        let obdAmbientValues = series.values(for: OBDPIDRequest(service: 0x01, pid: 0x46))
        let obdAmbient = AnalysisTelemetrySeries.mean(of: obdAmbientValues)
        let envSummary = snapshot.map {
            AnalysisEnvironmentAggregator.summarize(snapshot: $0, obdAmbientCelsius: obdAmbient)
        }
        let electricalSamples = buildElectricalSamples(from: series)
        let milDistance = series.values(for: OBDPIDRequest(service: 0x01, pid: 0x21)).last
        let clearedDistance = series.values(for: OBDPIDRequest(service: 0x01, pid: 0x31)).last
        let fingerprint = AnalysisSessionFingerprint(
            session: session,
            snapshot: snapshot,
            elevationSampleCount: elevations.count
        )
        return AnalysisCachedSession(
            fingerprint: fingerprint,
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

    /// 1 件の Raw ログエントリを定義照合・数式評価済みの `SessionTelemetrySampleInput` へ変換します。
    ///
    /// 責務: 未定義・未復号・範囲外値の 0 埋めを防ぎつつデコード結果を構築します。
    private static func decodeSample(
        _ entry: ConnectionSessionRawLogEntry,
        definitions: [OBDPIDRequest: OBDPIDDefinition],
        evaluator: OBDPIDFormulaEvaluator
    ) -> SessionTelemetrySampleInput {
        let request = OBDPIDRequest(service: entry.service, pid: entry.pid)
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
                isDecodable: false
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
            isDecodable: true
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
