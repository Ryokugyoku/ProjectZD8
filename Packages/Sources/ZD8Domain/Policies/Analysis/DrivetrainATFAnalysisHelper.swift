import Foundation

/// 駆動・トランスミッション解析におけるAT油温集計（`at_fluid_temperature` ベース＋旧互換）を切り出したヘルパーです。
nonisolated enum DrivetrainATFAnalysisHelper {
    /// 過去の未移行ログ互換のために保持する旧AT油温PID要求です。
    private static let legacyATFRequest = OBDPIDRequest(service: 0x21, pid: 0x17)
    /// 時間積分で許容するサンプル間ギャップ上限（秒）です。
    private static let maxSampleGapSeconds: Double = 5.0

    /// 1件の採用済みAT油温サンプル群のメタ情報とサンプル列です。
    private struct AdoptedSessionSamples {
        let request: OBDPIDRequest
        let label: String
        let points: [(observedAt: Date, sequence: Int64, value: Double)]
    }

    /// 複数セッションのテレメトリからAT油温統計と算出根拠を構築します。
    ///
    /// 責務: `.experimental` を除外し、セッション内重複を排除して実採用PIDのAT油温統計と `usedPIDs` を返します。
    /// - Parameters:
    ///   - sessions: 解析対象セッション入力配列（時系列整列済み）。
    ///   - highThresholdCelsius: 高温度帯しきい値（°C）。
    ///   - preferredRequest: 車両設定等で明示指定された優先PID要求（任意）。
    /// - Returns: AT油温サマリー。有効サンプル不在時は `nil`。
    static func analyzeATFTemperature(
        sessions: [DrivetrainAnalysisSessionInput],
        highThresholdCelsius: Double,
        preferredRequest: OBDPIDRequest? = nil
    ) -> ATFTemperatureSummary? {
        let safeThreshold = highThresholdCelsius.isFinite ? highThresholdCelsius : 110.0
        var values: [Double] = []
        var totalDuration = 0.0
        var highDuration = 0.0
        var usedPIDRefs: [CalculationEvidenceDescriptor.PIDReference] = []
        var seenRequests: Set<OBDPIDRequest> = []

        for session in sessions {
            guard let adopted = adoptSessionATFSamples(from: session.samples, preferredRequest: preferredRequest) else {
                continue
            }
            if seenRequests.insert(adopted.request).inserted {
                usedPIDRefs.append(.init(request: adopted.request, label: adopted.label))
            }
            values.append(contentsOf: adopted.points.map(\.value))
            let (sessionDuration, sessionHighDuration) = accumulateATFDuration(
                samples: adopted.points,
                highThresholdCelsius: safeThreshold
            )
            totalDuration += sessionDuration
            highDuration += sessionHighDuration
        }
        guard !values.isEmpty,
              let minTemp = values.min(),
              let maxTemp = values.max() else {
            return nil
        }
        let averageTemp = values.reduce(0, +) / Double(values.count)
        let highRatio = totalDuration > 0
            ? highDuration / totalDuration
            : Double(values.filter { $0 >= safeThreshold }.count) / Double(values.count)
        let evidence = makeATFEvidence(
            usedPIDs: usedPIDRefs,
            safeThreshold: safeThreshold,
            sampleCount: values.count
        )
        return ATFTemperatureSummary(
            maxTemperatureCelsius: maxTemp,
            averageTemperatureCelsius: averageTemp,
            minimumTemperatureCelsius: minTemp,
            highTemperatureThresholdCelsius: safeThreshold,
            highTemperatureDurationSeconds: highDuration,
            highTemperatureRatio: highRatio,
            sampleCount: values.count,
            evidence: evidence
        )
    }

    /// 1セッション内から重複排除済みのAT油温サンプルを採用します。
    ///
    /// 責務: `at_fluid_temperature` 候補および旧互換PIDから手動優先 → 標準 → 拡張（非レガシー優先）で単一PIDを採用します。
    private static func adoptSessionATFSamples(
        from samples: [SessionTelemetrySampleInput],
        preferredRequest: OBDPIDRequest?
    ) -> AdoptedSessionSamples? {
        let targetKey = CanonicalMetricKey.atFluidTemperature.rawValue
        let validATFSamples = samples.filter { isValidATFSample($0, targetKey: targetKey) }
        guard !validATFSamples.isEmpty else { return nil }
        let grouped = Dictionary(grouping: validATFSamples, by: \.request)
        guard let selectedRequest = selectAdoptedRequest(from: grouped, preferredRequest: preferredRequest),
              let selectedGroup = grouped[selectedRequest] else {
            return nil
        }
        let sortedPoints = extractSortedPoints(from: selectedGroup)
        let resolvedLabel = resolvePIDLabel(from: selectedGroup, request: selectedRequest)
        return AdoptedSessionSamples(request: selectedRequest, label: resolvedLabel, points: sortedPoints)
    }

    /// 1件のサンプルが有効なAT油温サンプルか判定します。
    ///
    /// 責務: `.verified` かつデコード可能・有限値・範囲内であり、`at_fluid_temperature` または旧互換要求に一致するかを確認します。
    private static func isValidATFSample(
        _ sample: SessionTelemetrySampleInput,
        targetKey: String
    ) -> Bool {
        guard sample.verificationStatus == .verified,
              sample.isDecodable,
              let value = sample.value,
              value.isFinite,
              DrivetrainTransmissionClassifier.isWithinSampleRange(sample: sample, value: value) else {
            return false
        }
        let normalizedMetric = sample.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalizedMetric == targetKey || sample.request == legacyATFRequest
    }

    /// 採用済みグループから時系列昇順のポイント列を抽出します。
    ///
    /// 責務: `observedAt` と `sequence` 順で決定的整列された値配列を返します。
    private static func extractSortedPoints(
        from group: [SessionTelemetrySampleInput]
    ) -> [(observedAt: Date, sequence: Int64, value: Double)] {
        group.compactMap { sample -> (observedAt: Date, sequence: Int64, value: Double)? in
            guard let value = sample.value else { return nil }
            return (sample.observedAt, sample.sequence, value)
        }.sorted { lhs, rhs in
            lhs.observedAt != rhs.observedAt ? lhs.observedAt < rhs.observedAt : lhs.sequence < rhs.sequence
        }
    }

    /// 候補グループから採用する単一 `OBDPIDRequest` を決定します。
    ///
    /// 責務: 手動採用元 → 標準PID → `at_fluid_temperature` 属性あり拡張PID → 旧互換PIDの順で1件を確定します。
    private static func selectAdoptedRequest(
        from grouped: [OBDPIDRequest: [SessionTelemetrySampleInput]],
        preferredRequest: OBDPIDRequest?
    ) -> OBDPIDRequest? {
        if let preferredRequest, grouped[preferredRequest] != nil {
            return preferredRequest
        }
        let targetKey = CanonicalMetricKey.atFluidTemperature.rawValue
        return grouped.keys.min { lhs, rhs in
            let lhsRank = candidateRank(request: lhs, samples: grouped[lhs] ?? [], targetKey: targetKey)
            let rhsRank = candidateRank(request: rhs, samples: grouped[rhs] ?? [], targetKey: targetKey)
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return (lhs.service, lhs.pid, lhs.header.map(Int.init) ?? -1)
                < (rhs.service, rhs.pid, rhs.header.map(Int.init) ?? -1)
        }
    }

    /// 採用優先順位を数値ランク（小さいほど優先）へ変換します。
    ///
    /// 責務: 標準PID（0）→ `at_fluid_temperature` 正規定義（1）→ 旧互換PID（2）の順を定義します。
    private static func candidateRank(
        request: OBDPIDRequest,
        samples: [SessionTelemetrySampleInput],
        targetKey: String
    ) -> Int {
        if request.service == 0x01 && request.header == nil {
            return 0
        }
        let hasCanonical = samples.contains {
            $0.canonicalMetricKey?.trimmingCharacters(in: .whitespacesAndNewlines) == targetKey
        }
        if hasCanonical {
            return 1
        }
        return 2
    }

    /// 採用サンプル群から `CalculationEvidenceDescriptor` 用の表示ラベルを決定します。
    ///
    /// 責務: `definition.nameKey` を優先採用し、未設定時のみ汎用 `obd.pid.<service>.<pid>.name` キーを補います。
    private static func resolvePIDLabel(
        from samples: [SessionTelemetrySampleInput],
        request: OBDPIDRequest
    ) -> String {
        if let explicitName = samples.lazy.compactMap(\.nameKey).first(where: {
            !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }) {
            return explicitName
        }
        let pidHex = request.pid > 0xFF
            ? String(format: "%04X", request.pid)
            : String(format: "%02X", request.pid)
        return String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
    }

    /// 単一セッション内のAT油温時系列から総滞在時間と高温度帯滞在時間を積分します。
    ///
    /// 責務: 通信途絶ギャップの上限を5.0秒に抑えながら、高温度帯滞在時間を積算します。
    private static func accumulateATFDuration(
        samples: [(observedAt: Date, sequence: Int64, value: Double)],
        highThresholdCelsius: Double
    ) -> (totalSeconds: Double, highSeconds: Double) {
        guard samples.count >= 2 else { return (0, 0) }
        var total = 0.0
        var high = 0.0
        for idx in 1..<samples.count {
            let dt = min(max(0, samples[idx].observedAt.timeIntervalSince(samples[idx - 1].observedAt)), maxSampleGapSeconds)
            total += dt
            if samples[idx - 1].value >= highThresholdCelsius || samples[idx].value >= highThresholdCelsius {
                if samples[idx - 1].value >= highThresholdCelsius && samples[idx].value >= highThresholdCelsius {
                    high += dt
                } else {
                    high += dt * 0.5
                }
            }
        }
        return (total, high)
    }

    /// AT油温解析の算出根拠記述モデルを構築します。
    ///
    /// 責務: 実採用 `usedPIDs` と汎用化された抽出条件・限界事項を返します。
    private static func makeATFEvidence(
        usedPIDs: [CalculationEvidenceDescriptor.PIDReference],
        safeThreshold: Double,
        sampleCount: Int
    ) -> CalculationEvidenceDescriptor {
        let codes = usedPIDs.map(\.request.formattedCode).joined(separator: ", ")
        return CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.atf.evidence.title",
            usedPIDs: usedPIDs,
            usedWeatherMetrics: [],
            extractionConditions: [
                "AT 油温 PID（\(codes)）の有効数値サンプルを抽出（上限間隔 5.0 秒で時間積分）"
            ],
            formulaExpression: "high_ratio = sum(dt | temp >= threshold) / sum(dt)",
            referenceThresholds: [
                .init(label: "高温度帯参考しきい値", valueText: String(format: "%.0f °C", safeThreshold))
            ],
            sampleCount: sampleCount,
            limitations: [
                "AT 油温は対応する車両・アダプターで当該 PID を取得できたセッションのみ集計されます。"
            ]
        )
    }
}
