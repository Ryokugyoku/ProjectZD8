import Foundation

/// 駆動・トランスミッション解析（0.5 秒比による有段/CVT 自動判定・ギア段/CVT 集計・電スロ応答・AT 油温）ポリシーです。
nonisolated public struct DrivetrainAnalysisPolicy: Sendable {
    /// ペダル／スロットル対応付けペアです。
    private struct ThrottlePair {
        let observedAt: Date
        let pedalPercent: Double
        let throttlePercent: Double
    }

    /// ペダル／スロットル集計中間値です。
    private struct ThrottleAccumulation {
        var pairs: [ThrottlePair] = []
        var lags: [Double] = []
        var maxPedal: Double = 0
        var maxThrottle: Double = 0
    }

    private static let pedalRequests: [OBDPIDRequest] = [
        OBDPIDRequest(service: 0x01, pid: 0x49),
        OBDPIDRequest(service: 0x01, pid: 0x5A),
        OBDPIDRequest(service: 0x01, pid: 0x4A),
        OBDPIDRequest(service: 0x01, pid: 0x4B)
    ]
    private static let throttleRequests: [OBDPIDRequest] = [
        OBDPIDRequest(service: 0x01, pid: 0x11),
        OBDPIDRequest(service: 0x01, pid: 0x45),
        OBDPIDRequest(service: 0x01, pid: 0x4C),
        OBDPIDRequest(service: 0x01, pid: 0x47),
        OBDPIDRequest(service: 0x01, pid: 0x48)
    ]
    private static let atfTemperatureRequest = OBDPIDRequest(service: 0x21, pid: 0x17)
    private static let maxSampleGapSeconds: Double = 5.0

    /// ポリシーを初期化します。
    ///
    /// 責務: 決定論的な駆動・ミッション解析ポリシーを生成します。
    public init() {}

    /// 複数セッションのテレメトリと車両設定から駆動・ミッション解析を実行します。
    ///
    /// 責務: 0.5 秒ウィンドウ比による有段/CVT 判定・各モード集計・電スロ追従応答・AT 油温統計を一括算出します。
    /// - Parameters:
    ///   - sessions: 解析対象セッション群（時系列順を問わず内部で開始時刻昇順に整列します）。
    ///   - profile: 車両のトランスミッション解析設定。未設定時は `.auto` として扱います。
    ///   - atfHighTemperatureThresholdCelsius: AT 油温の高温度帯しきい値（°C、既定 110.0 °C）。
    /// - Returns: 駆動・ミッション解析の統合結果。
    public func analyze(
        sessions: [DrivetrainAnalysisSessionInput],
        profile: TransmissionAnalysisProfile? = nil,
        atfHighTemperatureThresholdCelsius: Double = 110.0
    ) -> DrivetrainAnalysisResult {
        let sortedSessions = sessions.sorted { lhs, rhs in
            lhs.startedAt != rhs.startedAt
                ? lhs.startedAt < rhs.startedAt
                : (lhs.sessionID?.rawValue.uuidString ?? "") < (rhs.sessionID?.rawValue.uuidString ?? "")
        }
        let windows = DrivetrainTransmissionClassifier.extractRatioWindows(
            from: sortedSessions,
            profile: profile
        )
        let classification = DrivetrainTransmissionClassifier.classifyKind(
            windows: windows,
            profile: profile
        )
        let steppedResult: DrivetrainSteppedAnalysisResult? = classification.effectiveKind == .stepped
            ? DrivetrainSteppedAnalyzer.buildSteppedResult(
                windows: windows,
                profile: profile,
                classification: classification
            )
            : nil
        let cvtResult: DrivetrainCVTAnalysisResult? = classification.effectiveKind == .cvt
            ? DrivetrainCVTAnalyzer.buildCVTResult(
                windows: windows,
                profile: profile,
                classification: classification
            )
            : nil
        let throttleResponse = analyzeElectronicThrottle(sessions: sortedSessions)
        let atfTemperature = analyzeATFTemperature(
            sessions: sortedSessions,
            highThresholdCelsius: atfHighTemperatureThresholdCelsius
        )
        let requestedMode = profile?.mode ?? .auto
        let validDuration = Double(windows.count) * DrivetrainTransmissionClassifier.windowDurationSeconds
        let classificationEvidence = makeClassificationEvidence(
            requestedMode: requestedMode,
            classification: classification,
            windowCount: windows.count
        )
        return DrivetrainAnalysisResult(
            requestedMode: requestedMode,
            effectiveTransmissionKind: classification.effectiveKind,
            isClassificationConfident: classification.isConfident,
            sessionCount: sortedSessions.count,
            validDrivingWindowCount: windows.count,
            validDrivingDurationSeconds: validDuration,
            steppedResult: steppedResult,
            cvtResult: cvtResult,
            throttleResponse: throttleResponse,
            atfTemperature: atfTemperature,
            classificationEvidence: classificationEvidence
        )
    }

    /// 種別判定結果に対する算出根拠記述モデルを構築します。
    ///
    /// 責務: 自動判定/手動指定の根拠・しきい値・サンプル数・限界事項をまとめます。
    private func makeClassificationEvidence(
        requestedMode: TransmissionKindSelection,
        classification: DrivetrainTransmissionClassifier.ClassificationOutcome,
        windowCount: Int
    ) -> CalculationEvidenceDescriptor {
        let conditionText = requestedMode == .auto
            ? "対数比 log(speed_kmh / rpm * 1000) のヒストグラムから離散ピーク集中率と谷深さで自動判定"
            : "ユーザー手動設定（\(requestedMode.rawValue)）を適用"
        var limitations = classification.limitations
        if windowCount == 0 {
            limitations.append("有効な走行ウィンドウ（rpm >= 400 かつ 車速 >= 5 km/h）が 0 件のため、有段/CVT 集計は算出されていません。")
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.classification.evidence.title",
            usedPIDs: [
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0C), label: "obd.pid.01.0C.name"),
                .init(request: OBDPIDRequest(service: 0x01, pid: 0x0D), label: "obd.pid.01.0D.name")
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                conditionText,
                "停止・アイドリング・極低速（rpm < 400 または 車速 < 5 km/h）を除外"
            ],
            formulaExpression: "log_ratio = ln((speed_kmh / rpm) * 1000)",
            referenceThresholds: [
                .init(label: "ピーク集中率基準", valueText: ">= 55%"),
                .init(label: "ピーク間谷深さ比", valueText: "< 55%"),
                .init(label: "最小判定ウィンドウ数", valueText: "20 windows (10 s)")
            ],
            sampleCount: windowCount,
            limitations: limitations
        )
    }

    // MARK: - 電スロ応答

    /// アクセルペダル開度とスロットル開度から電スロ追従応答を解析します。
    ///
    /// 責務: ペダル/スロットル両 PID が揃う場合のみ追従比と踏み込み追従遅延を集計します。
    private func analyzeElectronicThrottle(
        sessions: [DrivetrainAnalysisSessionInput]
    ) -> ElectronicThrottleResponseSummary? {
        guard let pedalPID = selectPreferredRequest(from: Self.pedalRequests, in: sessions),
              let throttlePID = selectPreferredRequest(from: Self.throttleRequests, in: sessions) else {
            return nil
        }
        var acc = ThrottleAccumulation()
        for session in sessions {
            let pedals = DrivetrainTransmissionClassifier.extractValidSamples(request: pedalPID, in: session.samples)
            let throttles = DrivetrainTransmissionClassifier.extractValidSamples(request: throttlePID, in: session.samples)
            guard !pedals.isEmpty, !throttles.isEmpty else { continue }
            acc.maxPedal = max(acc.maxPedal, pedals.map(\.value).max() ?? 0)
            acc.maxThrottle = max(acc.maxThrottle, throttles.map(\.value).max() ?? 0)
            let sessionPairs = pairThrottleSamples(pedals: pedals, throttles: throttles)
            acc.pairs.append(contentsOf: sessionPairs)
            acc.lags.append(contentsOf: computeStepResponseLags(pedals: pedals, throttles: throttles))
        }
        let ratioSamples = acc.pairs
            .filter { $0.pedalPercent >= 5.0 }
            .map { $0.throttlePercent / $0.pedalPercent }
            .sorted()
        guard !acc.pairs.isEmpty, !ratioSamples.isEmpty else {
            return nil
        }
        let medianRatio = TelemetryMetricStatistics.quantile(ratioSamples, ratio: 0.5)
        let averageLag = acc.lags.isEmpty ? nil : acc.lags.reduce(0, +) / Double(acc.lags.count)
        let evidence = makeThrottleEvidence(
            pedalPID: pedalPID,
            throttlePID: throttlePID,
            sampleCount: acc.pairs.count,
            stepCount: acc.lags.count
        )
        return ElectronicThrottleResponseSummary(
            averageResponseLagSeconds: averageLag,
            medianThrottleToPedalRatio: medianRatio,
            peakPedalPercent: acc.maxPedal,
            peakThrottlePercent: acc.maxThrottle,
            stepEventCount: acc.lags.count,
            sampleCount: acc.pairs.count,
            evidence: evidence
        )
    }

    /// 優先順位リストから最初に有効サンプルを持つ PID を選出します。
    ///
    /// 責務: 複数候補 PID（例: 01/49 と 01/5A）から取得済みの最優先 PID を決定します。
    private func selectPreferredRequest(
        from candidates: [OBDPIDRequest],
        in sessions: [DrivetrainAnalysisSessionInput]
    ) -> OBDPIDRequest? {
        for candidate in candidates {
            let exists = sessions.contains { session in
                !DrivetrainTransmissionClassifier.extractValidSamples(request: candidate, in: session.samples).isEmpty
            }
            if exists { return candidate }
        }
        return nil
    }

    /// ペダルサンプルごとに 0.5 秒以内の最近傍スロットルサンプルを対応付けます。
    ///
    /// 責務: 時刻差が最小のスロットル観測値とペダル開度をペアリングします。
    private func pairThrottleSamples(
        pedals: [(observedAt: Date, sequence: Int64, value: Double)],
        throttles: [(observedAt: Date, sequence: Int64, value: Double)]
    ) -> [ThrottlePair] {
        var pairs: [ThrottlePair] = []
        var throttleIdx = 0
        for pedal in pedals {
            while throttleIdx + 1 < throttles.count {
                let currentDiff = abs(throttles[throttleIdx].observedAt.timeIntervalSince(pedal.observedAt))
                let nextDiff = abs(throttles[throttleIdx + 1].observedAt.timeIntervalSince(pedal.observedAt))
                if nextDiff <= currentDiff {
                    throttleIdx += 1
                } else {
                    break
                }
            }
            let diff = abs(throttles[throttleIdx].observedAt.timeIntervalSince(pedal.observedAt))
            if diff <= 0.5 {
                pairs.append(ThrottlePair(
                    observedAt: pedal.observedAt,
                    pedalPercent: pedal.value,
                    throttlePercent: throttles[throttleIdx].value
                ))
            }
        }
        return pairs
    }

    /// アクセル踏み込みステップに対するスロットル追従遅延時間を検出します。
    ///
    /// 責務: ペダル +5% 以上の立ち上がりから 2 秒以内のスロットル反応遅延（秒）を収集します。
    private func computeStepResponseLags(
        pedals: [(observedAt: Date, sequence: Int64, value: Double)],
        throttles: [(observedAt: Date, sequence: Int64, value: Double)]
    ) -> [Double] {
        guard pedals.count >= 2, !throttles.isEmpty else { return [] }
        var lags: [Double] = []
        var lastStepTime: Date?
        for idx in 1..<pedals.count {
            let dt = pedals[idx].observedAt.timeIntervalSince(pedals[idx - 1].observedAt)
            let deltaPedal = pedals[idx].value - pedals[idx - 1].value
            guard dt > 0, dt <= 1.0, deltaPedal >= 5.0 else { continue }
            if let lastStepTime, pedals[idx].observedAt.timeIntervalSince(lastStepTime) < 1.5 {
                continue
            }
            if let lag = measureSingleStepLag(stepTime: pedals[idx].observedAt, throttles: throttles) {
                lags.append(lag)
                lastStepTime = pedals[idx].observedAt
            }
        }
        return lags
    }

    /// 1 回の踏み込みステップ時刻に対するスロットル反応遅延を計測します。
    ///
    /// 責務: 踏み込み直前基準から +2.0% 以上変化した最初のスロットル時刻との差を返します。
    private func measureSingleStepLag(
        stepTime: Date,
        throttles: [(observedAt: Date, sequence: Int64, value: Double)]
    ) -> Double? {
        let baselineCandidates = throttles.filter {
            let diff = stepTime.timeIntervalSince($0.observedAt)
            return diff >= 0 && diff <= 1.0
        }
        guard let baseline = baselineCandidates.last else { return nil }
        for candidate in throttles {
            let lag = candidate.observedAt.timeIntervalSince(stepTime)
            guard lag >= 0, lag <= 2.0 else { continue }
            if candidate.value - baseline.value >= 2.0 {
                return lag
            }
        }
        return nil
    }

    /// 電スロ応答解析の算出根拠記述モデルを構築します。
    ///
    /// 責務: 使用 PID・条件・式・分解能に関する限界事項を構造化します。
    private func makeThrottleEvidence(
        pedalPID: OBDPIDRequest,
        throttlePID: OBDPIDRequest,
        sampleCount: Int,
        stepCount: Int
    ) -> CalculationEvidenceDescriptor {
        var limitations = [
            "OBD-II ポーリング周期の制約により、実測時刻差ベースの追従遅延にはサンプリング間隔分の量子化誤差が含まれます。"
        ]
        if stepCount == 0 {
            limitations.append("ペダル +5% 以上の明確な踏み込みイベントが検出されないため、追従遅延時間は算出されていません。")
        }
        return CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.throttle.evidence.title",
            usedPIDs: [
                .init(request: pedalPID, label: String(format: "obd.pid.%02X.%02X.name", pedalPID.service, pedalPID.pid)),
                .init(request: throttlePID, label: String(format: "obd.pid.%02X.%02X.name", throttlePID.service, throttlePID.pid))
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "ペダル開度 >= 5.0% かつ 時刻差 0.5 秒以内の最近傍ペアで追従比を算出",
                "1.0 秒以内にペダル開度 +5.0% 以上の立ち上がりからスロットル +2.0% 変化までの時間差を計測"
            ],
            formulaExpression: "ratio = median(throttle_% / pedal_%), lag = t_throttle_resp - t_pedal_step",
            referenceThresholds: [
                .init(label: "踏み込みステップ判定", valueText: "+5.0% / <= 1.0s"),
                .init(label: "追従判定増加幅", valueText: "+2.0%")
            ],
            sampleCount: sampleCount,
            limitations: limitations
        )
    }

    // MARK: - AT 油温

    /// AT 油温（`0x21/0x17`）の最大・平均・高温度帯滞在時間を集計します。
    ///
    /// 責務: サンプルが 1 件も存在しない場合は `nil` を返し、存在時のみ温度統計を算出します。
    private func analyzeATFTemperature(
        sessions: [DrivetrainAnalysisSessionInput],
        highThresholdCelsius: Double
    ) -> ATFTemperatureSummary? {
        let safeThreshold = highThresholdCelsius.isFinite ? highThresholdCelsius : 110.0
        var values: [Double] = []
        var totalDuration = 0.0
        var highDuration = 0.0

        for session in sessions {
            let samples = DrivetrainTransmissionClassifier.extractValidSamples(
                request: Self.atfTemperatureRequest,
                in: session.samples
            )
            guard !samples.isEmpty else { continue }
            values.append(contentsOf: samples.map(\.value))
            let (sessionDuration, sessionHighDuration) = accumulateATFDuration(
                samples: samples,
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
        let evidence = CalculationEvidenceDescriptor(
            title: "analysis.drivetrain.atf.evidence.title",
            usedPIDs: [
                .init(request: Self.atfTemperatureRequest, label: "obd.pid.zd8.21.17.name")
            ],
            usedWeatherMetrics: [],
            extractionConditions: [
                "AT 油温 PID（21/17）の有効数値サンプルを抽出（上限間隔 5.0 秒で時間積分）"
            ],
            formulaExpression: "high_ratio = sum(dt | temp >= threshold) / sum(dt)",
            referenceThresholds: [
                .init(label: "高温度帯参考しきい値", valueText: String(format: "%.0f °C", safeThreshold))
            ],
            sampleCount: values.count,
            limitations: [
                "AT 油温は車種専用 PID（21/17）に対応する車両・アダプター取得時のみ表示されます。"
            ]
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

    /// 単一セッション内の AT 油温時系列から総滞在時間と高温度帯滞在時間を積分します。
    ///
    /// 責務: 通信途絶ギャップの上限を 5.0 秒に抑えながら、高温度帯滞在時間を積算します。
    private func accumulateATFDuration(
        samples: [(observedAt: Date, sequence: Int64, value: Double)],
        highThresholdCelsius: Double
    ) -> (totalSeconds: Double, highSeconds: Double) {
        guard samples.count >= 2 else { return (0, 0) }
        var total = 0.0
        var high = 0.0
        for idx in 1..<samples.count {
            let dt = min(max(0, samples[idx].observedAt.timeIntervalSince(samples[idx - 1].observedAt)), Self.maxSampleGapSeconds)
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
}
