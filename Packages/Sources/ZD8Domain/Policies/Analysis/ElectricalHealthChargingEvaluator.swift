import Foundation

/// 充電収支バランスおよび電装観察安定指標を算出する内部ヘルパーです。
nonisolated enum ElectricalHealthChargingEvaluator {
    /// 充電時間集計の中間結果です。
    private struct DurationAccumulation {
        var totalSeconds: Double = 0
        var adequateSeconds: Double = 0
        var validSamples: Int = 0
        var adequateSamples: Int = 0
    }

    /// 充電収支算出のしきい値パラメータです。
    struct Parameters {
        let lowStartingVoltageThresholdVolts: Double
        let adequateChargingMinVolts: Double
        let adequateChargingMaxVolts: Double
        let shortTripDistanceThresholdKilometers: Double
        let shortTripDurationThresholdSeconds: TimeInterval
        let maxSampleGapSeconds: TimeInterval
    }

    /// 短距離走行比率と適正充電帯滞在時間から充電収支バランスを算出します。
    ///
    /// 責務: 適正充電時間比率と短距離トリップ比率を組み合わせ、充電回復傾向を評価します。
    static func computeChargingBalance(
        sessions: [ElectricalHealthSessionInput],
        perSession: [ElectricalHealthSessionExtractor.SessionExtraction],
        parameters: Parameters
    ) -> ElectricalHealthAnalysisResult.ChargingBalanceSummary {
        var evaluatedTrips = 0
        var shortTrips = 0
        var duration = DurationAccumulation()

        for index in sessions.indices {
            if let isShort = evaluateIsShortTrip(
                session: sessions[index],
                validVoltages: perSession[index].validVoltages,
                parameters: parameters
            ) {
                evaluatedTrips += 1
                if isShort { shortTrips += 1 }
            }
            accumulateChargingDuration(
                validVoltages: perSession[index].validVoltages,
                parameters: parameters,
                into: &duration
            )
        }

        let shortRatio = evaluatedTrips > 0 ? Double(shortTrips) / Double(evaluatedTrips) : nil
        let chargingRatio = resolveChargingRatio(from: duration)
        let balanceScore = computeBalanceScore(chargingRatio: chargingRatio, shortTripRatio: shortRatio)
        let status: ElectricalHealthAnalysisResult.ChargingBalanceSummary.BalanceStatus = if let balanceScore {
            balanceScore >= 70.0 ? .balanced : .lowRecoveryTendency
        } else {
            .insufficientData
        }
        return ElectricalHealthAnalysisResult.ChargingBalanceSummary(
            status: status,
            balanceScore: balanceScore,
            evaluatedTripCount: evaluatedTrips,
            shortTripCount: shortTrips,
            shortTripRatio: shortRatio,
            totalObservedDurationSeconds: duration.totalSeconds,
            adequateChargingDurationSeconds: duration.adequateSeconds,
            adequateChargingTimeRatio: chargingRatio
        )
    }

    /// 電圧指標・充電収支・MIL 記録から観察安定指標（`0...100`）を算出します。
    ///
    /// 責務: 電圧範囲外減点・充電収支減点・MIL 点灯距離減点を合算し、0〜100 の観察安定指標を返します。
    static func computeObservationStabilityScore(
        startingMin: Double?,
        drivingAvg: Double?,
        drivingMax: Double?,
        chargingBalance: ElectricalHealthAnalysisResult.ChargingBalanceSummary,
        latestMILOnDistance: Double?,
        parameters: Parameters
    ) -> Double {
        let voltagePenalty = computeVoltagePenalty(
            startingMin: startingMin,
            drivingAvg: drivingAvg,
            drivingMax: drivingMax,
            parameters: parameters
        )
        let balancePenalty = computeBalanceAndDiagnosticPenalty(
            chargingBalance: chargingBalance,
            latestMILOnDistance: latestMILOnDistance
        )
        return min(max(100.0 - voltagePenalty - balancePenalty, 0.0), 100.0)
    }

    /// 始動電圧・走行充電電圧の基準外れに対する減点合計を算出します。
    ///
    /// 責務: 始動電圧低下・充電低位・充電高位の有界減点を合算します。
    private static func computeVoltagePenalty(
        startingMin: Double?,
        drivingAvg: Double?,
        drivingMax: Double?,
        parameters: Parameters
    ) -> Double {
        var penalty = 0.0
        if let startingMin, startingMin < parameters.lowStartingVoltageThresholdVolts {
            penalty += min(30.0, (parameters.lowStartingVoltageThresholdVolts - startingMin) * 20.0)
        }
        if let drivingAvg, drivingAvg < parameters.adequateChargingMinVolts {
            penalty += min(30.0, (parameters.adequateChargingMinVolts - drivingAvg) * 25.0)
        }
        if let drivingMax, drivingMax > parameters.adequateChargingMaxVolts {
            penalty += min(25.0, (drivingMax - parameters.adequateChargingMaxVolts) * 25.0)
        }
        return penalty
    }

    /// 充電収支および MIL 記録に対する減点合計を算出します。
    ///
    /// 責務: 適正充電滞在不足・短距離高比率・MIL 点灯走行距離の有界減点を合算します。
    private static func computeBalanceAndDiagnosticPenalty(
        chargingBalance: ElectricalHealthAnalysisResult.ChargingBalanceSummary,
        latestMILOnDistance: Double?
    ) -> Double {
        var penalty = 0.0
        if let ratio = chargingBalance.adequateChargingTimeRatio, ratio < 0.70 {
            penalty += min(15.0, (0.70 - ratio) * 25.0)
        }
        if let shortRatio = chargingBalance.shortTripRatio, shortRatio > 0.60 {
            penalty += min(10.0, (shortRatio - 0.60) * 25.0)
        }
        if (latestMILOnDistance ?? 0) > 0 {
            penalty += 15.0
        }
        return penalty
    }

    /// セッションが短距離走行に該当するかを判定します。
    ///
    /// 責務: 距離が取得済みなら距離基準、未取得なら記録時間基準で短距離トリップを判定します。
    private static func evaluateIsShortTrip(
        session: ElectricalHealthSessionInput,
        validVoltages: [(observedAt: Date, voltage: Double)],
        parameters: Parameters
    ) -> Bool? {
        if let distance = session.distanceKilometers, distance.isFinite, distance >= 0 {
            return distance < parameters.shortTripDistanceThresholdKilometers
        }
        if let endedAt = session.endedAt, endedAt >= session.startedAt {
            return endedAt.timeIntervalSince(session.startedAt) < parameters.shortTripDurationThresholdSeconds
        }
        if let first = validVoltages.first?.observedAt,
           let last = validVoltages.last?.observedAt,
           validVoltages.count >= 2,
           last >= first {
            return last.timeIntervalSince(first) < parameters.shortTripDurationThresholdSeconds
        }
        return nil
    }

    /// 1 セッション内の適正充電帯滞在時間を積算します。
    ///
    /// 責務: サンプル間隔を上限付きで積分し、適正充電電圧帯の滞在時間とサンプル数を加算します。
    private static func accumulateChargingDuration(
        validVoltages: [(observedAt: Date, voltage: Double)],
        parameters: Parameters,
        into acc: inout DurationAccumulation
    ) {
        let range = parameters.adequateChargingMinVolts...parameters.adequateChargingMaxVolts
        acc.validSamples += validVoltages.count
        acc.adequateSamples += validVoltages.filter { range.contains($0.voltage) }.count
        guard validVoltages.count >= 2 else { return }
        for index in 0..<(validVoltages.count - 1) {
            let current = validVoltages[index]
            let next = validVoltages[index + 1]
            let dt = min(max(0, next.observedAt.timeIntervalSince(current.observedAt)), parameters.maxSampleGapSeconds)
            acc.totalSeconds += dt
            if range.contains(current.voltage) {
                acc.adequateSeconds += dt
            }
        }
    }

    /// 蓄積した時間・サンプル数から適正充電滞在比率を返します。
    ///
    /// 責務: 時間積分が有効なら時間比率を優先し、0 秒時はサンプル件数比率へフォールバックします。
    private static func resolveChargingRatio(from duration: DurationAccumulation) -> Double? {
        if duration.totalSeconds > 0 {
            return duration.adequateSeconds / duration.totalSeconds
        }
        if duration.validSamples > 0 {
            return Double(duration.adequateSamples) / Double(duration.validSamples)
        }
        return nil
    }

    /// 適正充電滞在比率と短距離走行比率から `0...100` の充電収支バランス指標を計算します。
    ///
    /// 責務: 利用可能な比率のみを用いて充電回復バランスを 0〜100 へ正規化します。
    private static func computeBalanceScore(chargingRatio: Double?, shortTripRatio: Double?) -> Double? {
        let raw: Double?
        switch (chargingRatio, shortTripRatio) {
        case let (charging?, short?):
            raw = charging * 65.0 + (1.0 - short) * 35.0
        case let (charging?, nil):
            raw = charging * 100.0
        case let (nil, short?):
            raw = (1.0 - short) * 100.0
        case (nil, nil):
            raw = nil
        }
        return raw.map { min(max($0, 0.0), 100.0) }
    }
}
