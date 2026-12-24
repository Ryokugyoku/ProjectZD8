import Foundation

/// 単一セッションのテレメトリ入力から決定論的な5系統観察・カバレッジ・注目時刻を構築するポリシーです。
nonisolated public struct SessionTelemetryObservationPolicy: Sendable {
    /// 検証を通過した1件の数値サンプル内部表現です。
    private struct ValidSample {
        let sequence: Int64
        let observedAt: Date
        let request: OBDPIDRequest
        let nameKey: String
        let value: Double
        let unit: String
        let vehicleModelCode: String?
        let canonicalMetricKey: String?
    }

    /// 検証・分類結果の集計中間データです。
    private struct ValidationBucket {
        var validByRequest: [OBDPIDRequest: [ValidSample]] = [:]
        var canonicalKeyByRequest: [OBDPIDRequest: String] = [:]
        var outOfRangeBySystem: [TelemetryObservationSystem: Int] = [:]
        var validCount = 0
        var outOfRangeCount = 0
        var nonDecodableCount = 0
    }

    /// ポリシーを初期化します。
    ///
    /// 責務: 決定論的な単一セッション観察ポリシーを生成します。
    public init() {}

    /// 1セッション分の入力サンプルから決定論的観察結果を構築します。
    ///
    /// 責務: 値域検証・5系統振り分け・ロバスト統計算出・走行タイプ判定・注目時刻抽出を一貫実行します。
    /// - Parameters:
    ///   - samples: セッションのPIDサンプル入力配列。
    ///   - sessionID: 接続セッションID（任意）。
    ///   - startedAt: セッション開始日時。
    ///   - endedAt: セッション終了日時（任意）。
    ///   - distanceKilometers: セッション走行距離（km、任意）。
    ///   - isInterrupted: 中断終了したセッションか。
    ///   - environmentSnapshot: 任意の走行環境スナップショット。
    ///   - environmentSummary: 構築済みの安全環境要約（指定時は優先）。
    /// - Returns: 単一セッション観察結果。
    public func observe(
        samples: [SessionTelemetrySampleInput],
        sessionID: ConnectionSessionID? = nil,
        startedAt: Date,
        endedAt: Date? = nil,
        distanceKilometers: Double? = nil,
        isInterrupted: Bool = false,
        environmentSnapshot: DrivingEnvironmentSnapshot? = nil,
        environmentSummary: SessionTelemetryEnvironmentSummary? = nil
    ) -> SessionTelemetryObservation {
        let verifiedSamples = samples.filter { $0.verificationStatus == .verified }
        let bucket = validateAndGroup(samples: verifiedSamples)
        let metricsBySystem = buildMetricsBySystem(
            from: bucket.validByRequest,
            canonicalKeyByRequest: bucket.canonicalKeyByRequest
        )
        let systemObservations = buildSystemObservations(
            metricsBySystem: metricsBySystem,
            outOfRangeBySystem: bucket.outOfRangeBySystem,
            canonicalKeyByRequest: bucket.canonicalKeyByRequest
        )
        let coverage = TelemetryObservationCoverage(systemCoverages: systemObservations.map(\.coverage))
        let durationSeconds = resolveDurationSeconds(
            startedAt: startedAt,
            endedAt: endedAt,
            samples: verifiedSamples
        )
        let validDistance = validDistanceKilometers(distanceKilometers)
        let drivingType = classifyDrivingType(
            metricsBySystem: metricsBySystem,
            durationSeconds: durationSeconds,
            distanceKilometers: validDistance
        )
        let highlightEvents = extractHighlightEvents(
            from: metricsBySystem,
            canonicalKeyByRequest: bucket.canonicalKeyByRequest
        )
        let resolvedEnvironment = resolveEnvironmentSummary(
            explicitSummary: environmentSummary,
            snapshot: environmentSnapshot,
            metricsBySystem: metricsBySystem
        )

        return SessionTelemetryObservation(
            sessionID: sessionID,
            startedAt: startedAt,
            endedAt: endedAt,
            durationSeconds: durationSeconds,
            distanceKilometers: validDistance,
            isInterrupted: isInterrupted,
            drivingType: drivingType,
            systemObservations: systemObservations,
            coverage: coverage,
            highlightEvents: highlightEvents,
            environmentSummary: resolvedEnvironment,
            totalInputRowCount: samples.count,
            validNumericSampleCount: bucket.validCount,
            excludedOutOfRangeCount: bucket.outOfRangeCount,
            nonDecodableSampleCount: bucket.nonDecodableCount
        )
    }

    /// 入力サンプルを検証し、有効サンプルをPID単位でグルーピングします。
    ///
    /// 責務: 未デコード・非有限値・定義範囲外を0埋めせず除外計上し、有効値のみ抽出します。
    /// - Parameter samples: 入力サンプル配列。
    /// - Returns: 有効サンプルと除外件数の集計バケット。
    private func validateAndGroup(samples: [SessionTelemetrySampleInput]) -> ValidationBucket {
        var bucket = ValidationBucket()
        for sample in samples {
            guard sample.verificationStatus == .verified else { continue }
            let cleanCanonicalKey = sample.canonicalMetricKey?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let canonicalKey = (cleanCanonicalKey?.isEmpty == false) ? cleanCanonicalKey : nil
            if let canonicalKey, bucket.canonicalKeyByRequest[sample.request] == nil {
                bucket.canonicalKeyByRequest[sample.request] = canonicalKey
            }
            guard sample.isDecodable, let value = sample.value else {
                bucket.nonDecodableCount += 1
                continue
            }
            guard isWithinValidRange(value: value, minimum: sample.minimumValue, maximum: sample.maximumValue) else {
                bucket.outOfRangeCount += 1
                let system = TelemetryObservationSystem.system(for: sample.request, canonicalMetricKey: canonicalKey)
                bucket.outOfRangeBySystem[system, default: 0] += 1
                continue
            }
            let resolvedNameKey = sample.nameKey?.isEmpty == false
                ? (sample.nameKey ?? fallbackNameKey(for: sample.request))
                : fallbackNameKey(for: sample.request)
            let validSample = ValidSample(
                sequence: sample.sequence,
                observedAt: sample.observedAt,
                request: sample.request,
                nameKey: resolvedNameKey,
                value: value,
                unit: sample.unit ?? "",
                vehicleModelCode: sample.vehicleModelCode,
                canonicalMetricKey: canonicalKey
            )
            bucket.validByRequest[sample.request, default: []].append(validSample)
            bucket.validCount += 1
        }
        return bucket
    }

    /// 数値が有限かつ定義された上下限の範囲内かを判定します。
    ///
    /// 責務: NaN/InfinityおよびPID定義範囲逸脱値を検出します。
    /// - Parameters:
    ///   - value: 検査対象数値。
    ///   - minimum: 許容最小値。
    ///   - maximum: 許容最大値。
    /// - Returns: 有効範囲内なら `true`。
    private func isWithinValidRange(value: Double, minimum: Double?, maximum: Double?) -> Bool {
        guard value.isFinite else { return false }
        if let minimum, minimum.isFinite, value < minimum { return false }
        if let maximum, maximum.isFinite, value > maximum { return false }
        return true
    }

    /// PIDごとにロバスト統計とピーク時刻を算出し、5系統へ分類します。
    ///
    /// 責務: 同一PIDの時系列サンプルから統計量・最大時刻・最小時刻を計算します。
    /// - Parameter validByRequest: PID別の有効サンプル辞書。
    /// - Returns: 系統別の未整列指標観察配列辞書。
    private func buildMetricsBySystem(
        from validByRequest: [OBDPIDRequest: [ValidSample]],
        canonicalKeyByRequest: [OBDPIDRequest: String]
    ) -> [TelemetryObservationSystem: [SessionTelemetryObservation.MetricObservation]] {
        var result: [TelemetryObservationSystem: [SessionTelemetryObservation.MetricObservation]] = [:]
        for (request, group) in validByRequest {
            let sortedGroup = group.sorted { lhs, rhs in
                if lhs.observedAt != rhs.observedAt {
                    return lhs.observedAt < rhs.observedAt
                }
                return lhs.sequence < rhs.sequence
            }
            guard let statistics = TelemetryMetricStatistics.compute(from: sortedGroup.map(\.value)),
                  let first = sortedGroup.first,
                  let peakSample = sortedGroup.max(by: { $0.value < $1.value }),
                  let minSample = sortedGroup.min(by: { $0.value < $1.value }) else {
                continue
            }
            let canonicalKey = canonicalKeyByRequest[request] ?? first.canonicalMetricKey
            let system = TelemetryObservationSystem.system(for: request, canonicalMetricKey: canonicalKey)
            let metric = SessionTelemetryObservation.MetricObservation(
                request: request,
                system: system,
                nameKey: first.nameKey,
                unit: first.unit,
                vehicleModelCode: first.vehicleModelCode,
                isPrimary: false,
                statistics: statistics,
                peakObservedAt: peakSample.observedAt,
                minimumObservedAt: minSample.observedAt
            )
            result[system, default: []].append(metric)
        }
        return result
    }

    /// 5系統すべての観察結果（主要指標最大3件・その他・カバレッジ）を構築します。
    ///
    /// 責務: 取得0件の系統や未取得基準PIDを省略せず、5系統固定順の観察結果を返します。
    /// - Parameters:
    ///   - metricsBySystem: 系統別の指標配列辞書。
    ///   - outOfRangeBySystem: 系統別の範囲外除外件数辞書。
    ///   - canonicalKeyByRequest: `OBDPIDRequest` ごとの共通指標キー辞書。
    /// - Returns: 5系統分の観察結果配列。
    private func buildSystemObservations(
        metricsBySystem: [TelemetryObservationSystem: [SessionTelemetryObservation.MetricObservation]],
        outOfRangeBySystem: [TelemetryObservationSystem: Int],
        canonicalKeyByRequest: [OBDPIDRequest: String]
    ) -> [SessionTelemetryObservation.SystemObservation] {
        TelemetryObservationSystem.allCases
            .sorted { $0.displayOrder < $1.displayOrder }
            .map { system in
                let rawMetrics = metricsBySystem[system] ?? []
                let partitioned = system.partitionMetrics(
                    rawMetrics,
                    requestOf: \.request,
                    canonicalMetricKeyOf: { canonicalKeyByRequest[$0.request] }
                )
                let primary = partitioned.primary.map { markPrimary($0, isPrimary: true) }
                let secondary = partitioned.secondary.map { markPrimary($0, isPrimary: false) }
                let observedRequests = Set(rawMetrics.map(\.request))
                let missingBaseline = system.baselineExpectedRequests.filter { !observedRequests.contains($0) }
                let totalSamples = rawMetrics.reduce(0) { $0 + $1.statistics.sampleCount }
                let coverage = SystemTelemetryCoverage(
                    system: system,
                    observedPIDCount: rawMetrics.count,
                    baselineExpectedPIDCount: system.baselineExpectedRequests.count,
                    missingBaselinePIDs: missingBaseline,
                    totalSampleCount: totalSamples,
                    excludedOutOfRangeCount: outOfRangeBySystem[system] ?? 0
                )
                return SessionTelemetryObservation.SystemObservation(
                    system: system,
                    primaryMetrics: primary,
                    secondaryMetrics: secondary,
                    coverage: coverage
                )
            }
    }

    /// 指標観察の `isPrimary` フラグを更新したコピーを返します。
    ///
    /// 責務: 主要指標フラグを確定させた新しい `MetricObservation` を返します。
    private func markPrimary(
        _ metric: SessionTelemetryObservation.MetricObservation,
        isPrimary: Bool
    ) -> SessionTelemetryObservation.MetricObservation {
        SessionTelemetryObservation.MetricObservation(
            request: metric.request,
            system: metric.system,
            nameKey: metric.nameKey,
            unit: metric.unit,
            vehicleModelCode: metric.vehicleModelCode,
            isPrimary: isPrimary,
            statistics: metric.statistics,
            peakObservedAt: metric.peakObservedAt,
            minimumObservedAt: metric.minimumObservedAt
        )
    }

    /// セッションの継続時間（秒）を安全に解決します。
    ///
    /// 責務: 終了時刻があれば開始〜終了差を用い、未終了時はサンプル時刻幅から非負の継続秒を算出します。
    private func resolveDurationSeconds(
        startedAt: Date,
        endedAt: Date?,
        samples: [SessionTelemetrySampleInput]
    ) -> TimeInterval {
        if let endedAt {
            return max(0, endedAt.timeIntervalSince(startedAt))
        }
        guard let maxObserved = samples.map(\.observedAt).max() else {
            return 0
        }
        return max(0, maxObserved.timeIntervalSince(startedAt))
    }

    /// 走行距離（km）が有限かつ0以上の場合のみ有効値として返します。
    ///
    /// 責務: 異常値（負値やNaN）を無言で0に置換せず `nil` として除外します。
    private func validDistanceKilometers(_ distance: Double?) -> Double? {
        guard let distance, distance.isFinite, distance >= 0 else { return nil }
        return distance
    }

    /// 車速・回転数・負荷・時間・距離から決定論的な走行タイプを判定します。
    ///
    /// 責務: 計測データの充実度と走行プロファイルに基づき、5種類の走行タイプを決定します。
    private func classifyDrivingType(
        metricsBySystem: [TelemetryObservationSystem: [SessionTelemetryObservation.MetricObservation]],
        durationSeconds: TimeInterval,
        distanceKilometers: Double?
    ) -> SessionDrivingType {
        let drivetrain = metricsBySystem[.drivetrainLoadThrottle] ?? []
        let speedStats = drivetrain.first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x0D) }?.statistics
        let rpmStats = drivetrain.first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x0C) }?.statistics
        let loadStats = drivetrain.first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x04) }?.statistics

        if speedStats == nil && rpmStats == nil {
            return .insufficientData
        }
        if isInsufficientSessionLength(durationSeconds: durationSeconds, speedStats: speedStats, rpmStats: rpmStats) {
            return .insufficientData
        }
        if isShortIdleOrCheck(durationSeconds: durationSeconds, distanceKilometers: distanceKilometers, speedStats: speedStats) {
            return .shortIdleOrCheck
        }
        if isHighwayCruising(speedStats: speedStats) {
            return .highwayCruising
        }
        if isSpiritedWinding(
            speedStats: speedStats,
            rpmStats: rpmStats,
            loadStats: loadStats,
            durationSeconds: durationSeconds,
            distanceKilometers: distanceKilometers
        ) {
            return .spiritedWinding
        }
        if speedStats != nil || (distanceKilometers ?? 0) >= 0.5 {
            return .cityStopAndGo
        }
        return .shortIdleOrCheck
    }

    /// 走行タイプを判定できる最小サンプル・時間条件に満たないかを判定します。
    ///
    /// 責務: 極端に短いテスト接続やサンプル不足を `.insufficientData` と判定します。
    private func isInsufficientSessionLength(
        durationSeconds: TimeInterval,
        speedStats: TelemetryMetricStatistics?,
        rpmStats: TelemetryMetricStatistics?
    ) -> Bool {
        let maxSamples = max(speedStats?.sampleCount ?? 0, rpmStats?.sampleCount ?? 0)
        return maxSamples < 3 && durationSeconds < 30
    }

    /// 短時間または低速・停車中心のセッションかを判定します。
    ///
    /// 責務: アイドリングや整備点検用途の短距離・低車速セッションを識別します。
    private func isShortIdleOrCheck(
        durationSeconds: TimeInterval,
        distanceKilometers: Double?,
        speedStats: TelemetryMetricStatistics?
    ) -> Bool {
        if let speedStats, speedStats.p95 < 15.0 {
            return true
        }
        if durationSeconds < 180, let distanceKilometers, distanceKilometers < 0.5 {
            return true
        }
        return false
    }

    /// 高速巡航主体の走行かを判定します。
    ///
    /// 責務: 車速中央値・p95・速度ばらつき（IQR）から巡航走行を識別します。
    private func isHighwayCruising(speedStats: TelemetryMetricStatistics?) -> Bool {
        guard let speedStats else { return false }
        if speedStats.median >= 65.0 && speedStats.iqr <= 25.0 {
            return true
        }
        return speedStats.p95 >= 80.0 && speedStats.median >= 55.0
    }

    /// 高回転・高負荷域を含むスポーツ走行かを判定します。
    ///
    /// 責務: 実走行裏付けのもと回転数p95・負荷p95からワインディング走行を識別します。
    private func isSpiritedWinding(
        speedStats: TelemetryMetricStatistics?,
        rpmStats: TelemetryMetricStatistics?,
        loadStats: TelemetryMetricStatistics?,
        durationSeconds: TimeInterval,
        distanceKilometers: Double?
    ) -> Bool {
        guard hasMovingEvidence(
            speedStats: speedStats,
            durationSeconds: durationSeconds,
            distanceKilometers: distanceKilometers
        ) else {
            return false
        }
        return (rpmStats?.p95 ?? 0) >= 4000.0 || (loadStats?.p95 ?? 0) >= 75.0
    }

    /// 停車中空吹かしを除外するための実走行裏付けがあるかを判定します。
    ///
    /// 責務: 車速統計、または車速 PID 欠測時の実走行距離と平均車速から実走行状態を確認します。
    private func hasMovingEvidence(
        speedStats: TelemetryMetricStatistics?,
        durationSeconds: TimeInterval,
        distanceKilometers: Double?
    ) -> Bool {
        if let speedStats {
            return speedStats.median >= 25.0 || speedStats.p95 >= 40.0
        }
        guard let distanceKilometers, distanceKilometers >= 0.5, durationSeconds > 0 else { return false }
        return (distanceKilometers / (durationSeconds / 3_600.0)) >= 25.0
    }

    /// 主要な注目イベントと根拠実時刻を抽出します。
    ///
    /// 責務: `SessionTelemetryHighlightRule` を各指標へ適用し、時刻ジャンプ可能なイベント一覧を返します。
    private func extractHighlightEvents(
        from metricsBySystem: [TelemetryObservationSystem: [SessionTelemetryObservation.MetricObservation]],
        canonicalKeyByRequest: [OBDPIDRequest: String]
    ) -> [SessionTelemetryHighlightEvent] {
        let allMetrics = metricsBySystem.values.flatMap { $0 }
        var events: [SessionTelemetryHighlightEvent] = []
        for rule in SessionTelemetryHighlightRule.defaultRules {
            guard let metric = rule.resolveMetric(
                in: allMetrics,
                canonicalKeyByRequest: canonicalKeyByRequest
            ) else {
                continue
            }
            if let event = makeHighlightEvent(from: metric, rule: rule) {
                events.append(event)
            }
        }
        return events.sorted { lhs, rhs in
            if lhs.severity != rhs.severity {
                return lhs.severity == .attentionPeak
            }
            if lhs.observedAt != rhs.observedAt {
                return lhs.observedAt < rhs.observedAt
            }
            return lhs.id < rhs.id
        }
    }

    /// 1件の注目ルールから該当指標のイベントを生成します。
    ///
    /// 責務: ピーク値・最小値と注意閾値を照合してイベント（または `nil`）を返します。
    private func makeHighlightEvent(
        from metric: SessionTelemetryObservation.MetricObservation,
        rule: SessionTelemetryHighlightRule
    ) -> SessionTelemetryHighlightEvent? {
        let targetValue = rule.picksMinimum ? metric.statistics.minimum : metric.statistics.maximum
        let targetDate = rule.picksMinimum ? metric.minimumObservedAt : metric.peakObservedAt
        if rule.eventKind == .milDistanceDetected && targetValue <= 0 {
            return nil
        }
        let isAttention = rule.matchesGreaterOrEqual
            ? targetValue >= rule.attentionThreshold
            : targetValue <= rule.attentionThreshold
        return SessionTelemetryHighlightEvent(
            system: metric.system,
            eventKind: rule.eventKind,
            observedAt: targetDate,
            evidenceRequest: metric.request,
            evidenceValue: targetValue,
            unit: metric.unit,
            severity: isAttention ? .attentionPeak : .info
        )
    }

    /// 環境要約を解決します。
    ///
    /// 責務: 明示要約を優先し、無ければスナップショットから安全要約を構築します。
    private func resolveEnvironmentSummary(
        explicitSummary: SessionTelemetryEnvironmentSummary?,
        snapshot: DrivingEnvironmentSnapshot?,
        metricsBySystem: [TelemetryObservationSystem: [SessionTelemetryObservation.MetricObservation]]
    ) -> SessionTelemetryEnvironmentSummary? {
        if let explicitSummary {
            return explicitSummary
        }
        guard let snapshot else { return nil }
        let obdAmbient = metricsBySystem[.powerAndEnvironment]?
            .first { $0.request == OBDPIDRequest(service: 0x01, pid: 0x46) }?
            .statistics.median
        return SessionTelemetryEnvironmentSummary(snapshot: snapshot, obdAmbientCelsius: obdAmbient)
    }

    /// 未登録PID用のフォールバック名称キーを返します。
    ///
    /// 責務: `nameKey` が空または未指定の場合でも一意な識別キーを補います。
    private func fallbackNameKey(for request: OBDPIDRequest) -> String {
        let pidHex = request.pid > 0xFF
            ? String(format: "%04X", request.pid)
            : String(format: "%02X", request.pid)
        return String(format: "obd.pid.%02X.%@.name", request.service, pidHex)
    }
}
