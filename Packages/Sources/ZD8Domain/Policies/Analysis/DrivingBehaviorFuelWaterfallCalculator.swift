import Foundation

/// MAF×λ（または燃料流量）に基づく理論燃費と気象・勾配・冷間アイドル負荷のウォーターフォール分解を行う内部計算器です。
nonisolated enum DrivingBehaviorFuelWaterfallCalculator {
    /// 1 秒単位の燃費計算用統合バケットです。
    private struct SecondBucket {
        var mafSum: Double = 0
        var mafCount: Int = 0
        var fuelRateSum: Double = 0
        var fuelRateCount: Int = 0
        var lambdaSum: Double = 0
        var lambdaCount: Int = 0
        var speedSum: Double = 0
        var speedCount: Int = 0
        var coolantSum: Double = 0
        var coolantCount: Int = 0
    }

    /// 全セッション合算の燃料・負荷集計中間値です。
    private struct WaterfallAccumulation {
        var distanceKilometers: Double = 0
        var fuelLiters: Double = 0
        var gradeFuelLossLiters: Double = 0
        var weatherAeroFuelLossLiters: Double = 0
        var coldAndIdleFuelLossLiters: Double = 0
        var usedMeasuredLambda: Bool = false
        var usedMAF: Bool = false
        var usedFuelRate: Bool = false
        var usedElevation: Bool = false
        var usedWeather: Bool = false
        var missingAirDensity: Bool = false
        var missingHeadwind: Bool = false
        var sampleCount: Int = 0
    }

    private static let mafRequest = OBDPIDRequest(service: 0x01, pid: 0x10)
    private static let fuelRateRequest = OBDPIDRequest(service: 0x01, pid: 0x5E)
    private static let lambdaRequests: [OBDPIDRequest] = [
        OBDPIDRequest(service: 0x01, pid: 0x44),
        OBDPIDRequest(service: 0x01, pid: 0x24),
        OBDPIDRequest(service: 0x01, pid: 0x34)
    ]
    private static let speedRequest = OBDPIDRequest(service: 0x01, pid: 0x0D)
    private static let coolantRequest = OBDPIDRequest(service: 0x01, pid: 0x05)

    private static let gasolineLHVJoulesPerLiter: Double = 34_200_000.0
    private static let standardAirDensityKgM3: Double = 1.225
    private static let gravityAcceleration: Double = 9.80665
    private static let downhillRecoveryFactor: Double = 0.45
    private static let maxBucketGapSeconds: Double = 5.0

    /// セッション群から理論燃費と各負荷要因のウォーターフォール分解を算出します。
    ///
    /// 責務: 燃料系 PID と走行距離が取得できたセッションを合算し、ベース燃費と各影響量（km/L）へ分解します。
    static func calculate(
        sessions: [DrivingBehaviorSessionInput],
        elevationSummaries: [DrivingBehaviorElevationAnalyzer.SessionElevationSummary],
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> FuelEconomyWaterfallResult? {
        var acc = WaterfallAccumulation()
        for (session, elevation) in zip(sessions, elevationSummaries) {
            accumulateSession(
                session: session,
                elevation: elevation,
                configuration: configuration,
                into: &acc
            )
        }
        guard acc.distanceKilometers > 0.05, acc.fuelLiters > 0.001 else {
            return nil
        }
        return buildResult(from: acc, configuration: configuration)
    }

    /// 1 セッション分の燃料消費・走行距離・勾配/気象/冷間負荷を累積します。
    ///
    /// 責務: 燃料供給データと有効走行距離が揃うセッションのみ負荷別燃料消費量を積算します。
    private static func accumulateSession(
        session: DrivingBehaviorSessionInput,
        elevation: DrivingBehaviorElevationAnalyzer.SessionElevationSummary,
        configuration: DrivingBehaviorAnalysisConfiguration,
        into acc: inout WaterfallAccumulation
    ) {
        let buckets = buildSecondBuckets(from: session.telemetrySamples, startedAt: session.startedAt)
        let fuelStats = integrateBuckets(
            buckets: buckets,
            environment: session.environmentSummary,
            configuration: configuration
        )
        guard fuelStats.totalFuelLiters > 0.001 else { return }
        let resolvedDistance = resolveSessionDistanceKm(
            explicitDistanceKm: session.distanceKilometers,
            elevation: elevation,
            integratedSpeedDistanceKm: fuelStats.speedDistanceKm
        )
        guard resolvedDistance > 0.05 else { return }

        acc.distanceKilometers += resolvedDistance
        acc.fuelLiters += fuelStats.totalFuelLiters
        acc.coldAndIdleFuelLossLiters += fuelStats.coldAndIdleLossLiters
        acc.weatherAeroFuelLossLiters += fuelStats.weatherAeroLossLiters
        acc.usedMeasuredLambda = acc.usedMeasuredLambda || fuelStats.usedMeasuredLambda
        acc.usedMAF = acc.usedMAF || fuelStats.usedMAF
        acc.usedFuelRate = acc.usedFuelRate || fuelStats.usedFuelRate
        acc.sampleCount += fuelStats.sampleCount

        if elevation.hasValidElevation {
            acc.usedElevation = true
            acc.gradeFuelLossLiters += computeGradeFuelLossLiters(elevation: elevation, configuration: configuration)
        }
        recordWeatherFlags(environment: session.environmentSummary, into: &acc)
    }

    /// 気象データの取得有無フラグを更新します。
    ///
    /// 責務: 空気密度・向かい風の欠損有無を記録し、`limitations` 生成に利用します。
    private static func recordWeatherFlags(
        environment: AnalysisEnvironmentSessionSummary?,
        into acc: inout WaterfallAccumulation
    ) {
        guard let environment else {
            acc.missingAirDensity = true
            acc.missingHeadwind = true
            return
        }
        if environment.airDensityKilogramsPerCubicMeter != nil {
            acc.usedWeather = true
        } else {
            acc.missingAirDensity = true
        }
        if environment.averageHeadwindMetersPerSecond != nil {
            acc.usedWeather = true
        } else {
            acc.missingHeadwind = true
        }
    }

    /// 1 秒単位のバケット辞書を構築します。
    ///
    /// 責務: テレメトリから必要 5 種の PID 有効値を 1 秒ウィンドウへ平均集約します。
    private static func buildSecondBuckets(
        from samples: [SessionTelemetrySampleInput],
        startedAt: Date
    ) -> [Int: SecondBucket] {
        var buckets: [Int: SecondBucket] = [:]
        for sample in samples where sample.isDecodable {
            guard let value = sample.value, value.isFinite,
                  DrivetrainTransmissionClassifier.isWithinSampleRange(sample: sample, value: value) else {
                continue
            }
            let sec = Int(floor(sample.observedAt.timeIntervalSince(startedAt)))
            if sample.request == mafRequest {
                buckets[sec, default: SecondBucket()].mafSum += value
                buckets[sec, default: SecondBucket()].mafCount += 1
            } else if sample.request == fuelRateRequest {
                buckets[sec, default: SecondBucket()].fuelRateSum += value
                buckets[sec, default: SecondBucket()].fuelRateCount += 1
            } else if lambdaRequests.contains(sample.request) {
                buckets[sec, default: SecondBucket()].lambdaSum += value
                buckets[sec, default: SecondBucket()].lambdaCount += 1
            } else if sample.request == speedRequest {
                buckets[sec, default: SecondBucket()].speedSum += value
                buckets[sec, default: SecondBucket()].speedCount += 1
            } else if sample.request == coolantRequest {
                buckets[sec, default: SecondBucket()].coolantSum += value
                buckets[sec, default: SecondBucket()].coolantCount += 1
            }
        }
        return buckets
    }

    /// バケット積分の作業状態です。
    private struct IntegrationState {
        var totalFuel: Double = 0
        var coldIdleLoss: Double = 0
        var aeroEnergyDelta: Double = 0
        var speedDistanceKm: Double = 0
        var usedLambda: Bool = false
        var usedMAF: Bool = false
        var usedFuelRate: Bool = false
        var fuelSampleCount: Int = 0
    }

    /// 1 秒バケット列を時間積分し、総消費燃料・冷間アイドル損失・空力負荷燃料・車速距離を算出します。
    ///
    /// 責務: 各 1 秒区間の燃料体積流量（L/s）と空力抵抗差分仕事から燃料消費を積算します。
    private static func integrateBuckets(
        buckets: [Int: SecondBucket],
        environment: AnalysisEnvironmentSessionSummary?,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> (
        totalFuelLiters: Double,
        coldAndIdleLossLiters: Double,
        weatherAeroLossLiters: Double,
        speedDistanceKm: Double,
        usedMeasuredLambda: Bool,
        usedMAF: Bool,
        usedFuelRate: Bool,
        sampleCount: Int
    ) {
        let sortedKeys = buckets.keys.sorted()
        guard !sortedKeys.isEmpty else {
            return (0, 0, 0, 0, false, false, false, 0)
        }
        var state = IntegrationState()
        for idx in sortedKeys.indices {
            guard let bucket = buckets[sortedKeys[idx]] else { continue }
            let dt = intervalSeconds(sortedKeys: sortedKeys, index: idx)
            integrateSingleBucket(
                bucket: bucket,
                dt: dt,
                environment: environment,
                configuration: configuration,
                into: &state
            )
        }
        let wheelEnergyPerLiter = gasolineLHVJoulesPerLiter * configuration.drivetrainThermalEfficiency
        let aeroFuelLoss = state.aeroEnergyDelta / wheelEnergyPerLiter
        return (
            state.totalFuel,
            state.coldIdleLoss,
            aeroFuelLoss,
            state.speedDistanceKm,
            state.usedLambda,
            state.usedMAF,
            state.usedFuelRate,
            state.fuelSampleCount
        )
    }

    /// 単一の 1 秒バケットの距離・消費燃料・冷間アイドル・空力仕事差分を状態へ加算します。
    ///
    /// 責務: 1 秒区間の燃費・負荷寄与を個別計算し累積状態へ反映します。
    private static func integrateSingleBucket(
        bucket: SecondBucket,
        dt: Double,
        environment: AnalysisEnvironmentSessionSummary?,
        configuration: DrivingBehaviorAnalysisConfiguration,
        into state: inout IntegrationState
    ) {
        let speedKmh = bucket.speedCount > 0 ? bucket.speedSum / Double(bucket.speedCount) : nil
        if let speedKmh { state.speedDistanceKm += (speedKmh / 3600.0) * dt }
        guard let flow = resolveFuelFlowLitersPerSecond(bucket: bucket, configuration: configuration) else {
            return
        }
        state.usedMAF = state.usedMAF || flow.usedMAF
        state.usedFuelRate = state.usedFuelRate || flow.usedFuelRate
        state.usedLambda = state.usedLambda || flow.usedMeasuredLambda
        state.fuelSampleCount += 1

        let fuelDelta = flow.litersPerSecond * dt
        state.totalFuel += fuelDelta
        let coolant = bucket.coolantCount > 0 ? bucket.coolantSum / Double(bucket.coolantCount) : nil
        state.coldIdleLoss += computeColdAndIdleFuelDelta(
            fuelDelta: fuelDelta,
            speedKmh: speedKmh,
            coolantCelsius: coolant,
            coldThreshold: configuration.coldEngineCoolantThresholdCelsius
        )
        accumulateWeatherAeroIfAvailable(
            speedKmh: speedKmh,
            dt: dt,
            environment: environment,
            cdArea: configuration.dragCoefficientAreaSquareMeters,
            into: &state.aeroEnergyDelta
        )
    }

    /// 気象データと有効車速が揃っている場合に空力仕事率差分を加算します。
    ///
    /// 責務: 5 km/h 以上かつ空気密度または向かい風観測時に空力エネルギー差分を積算します。
    private static func accumulateWeatherAeroIfAvailable(
        speedKmh: Double?,
        dt: Double,
        environment: AnalysisEnvironmentSessionSummary?,
        cdArea: Double,
        into aeroEnergyDelta: inout Double
    ) {
        guard let environment, let speedKmh, speedKmh >= 5.0 else { return }
        let hasWeather = environment.airDensityKilogramsPerCubicMeter != nil
            || environment.averageHeadwindMetersPerSecond != nil
        guard hasWeather else { return }
        let airDensity = environment.airDensityKilogramsPerCubicMeter ?? standardAirDensityKgM3
        let headwind = environment.averageHeadwindMetersPerSecond ?? 0.0
        aeroEnergyDelta += computeAeroEnergyDelta(
            speedMps: speedKmh / 3.6,
            airDensity: airDensity,
            headwindMps: headwind,
            cdArea: cdArea,
            dt: dt
        )
    }

    /// 1 秒バケットの代表時間幅（秒）を返します。
    ///
    /// 責務: 通信途絶ギャップの上限を 5.0 秒に制限した区間時間幅を算出します。
    private static func intervalSeconds(sortedKeys: [Int], index: Int) -> Double {
        if index + 1 < sortedKeys.count {
            return min(Double(sortedKeys[index + 1] - sortedKeys[index]), maxBucketGapSeconds)
        }
        return 1.0
    }

    /// バケットの MAF×λ または燃料流量から瞬時燃料消費速度（L/s）を算出します。
    ///
    /// 責務: MAF と λ を最優先し、MAF 欠損時は燃料流量 PID（01/5E）へフォールバックします。
    private static func resolveFuelFlowLitersPerSecond(
        bucket: SecondBucket,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> (litersPerSecond: Double, usedMAF: Bool, usedFuelRate: Bool, usedMeasuredLambda: Bool)? {
        if bucket.mafCount > 0 {
            let maf = bucket.mafSum / Double(bucket.mafCount)
            let hasLambda = bucket.lambdaCount > 0
            let lambda = hasLambda ? max(0.5, bucket.lambdaSum / Double(bucket.lambdaCount)) : 1.0
            let gramsPerSecond = maf / (configuration.stoichiometricAFR * lambda)
            let litersPerSecond = max(0, gramsPerSecond / configuration.fuelDensityGramsPerLiter)
            return (litersPerSecond, true, false, hasLambda)
        }
        if bucket.fuelRateCount > 0 {
            let litersPerHour = max(0, bucket.fuelRateSum / Double(bucket.fuelRateCount))
            return (litersPerHour / 3600.0, false, true, false)
        }
        return nil
    }

    /// 冷間走行・アイドリングによる追加燃料消費量（L）を算出します。
    ///
    /// 責務: 車速 3 km/h 未満をアイドリング損失、水温 75°C 未満走行を冷間増量損失として計上します。
    private static func computeColdAndIdleFuelDelta(
        fuelDelta: Double,
        speedKmh: Double?,
        coolantCelsius: Double?,
        coldThreshold: Double
    ) -> Double {
        if let speedKmh, speedKmh < 3.0 {
            return fuelDelta
        }
        if let coolantCelsius, coolantCelsius < coldThreshold {
            let ratio = min(0.25, max(0.0, ((coldThreshold - coolantCelsius) / max(1.0, coldThreshold)) * 0.25))
            return fuelDelta * ratio
        }
        return 0
    }

    /// 標準大気・無風に対する空力抵抗仕事率差分（J）を算出します。
    ///
    /// 責務: 湿り空気密度および向かい風成分から空力仕事差分を計算します。
    private static func computeAeroEnergyDelta(
        speedMps: Double,
        airDensity: Double,
        headwindMps: Double,
        cdArea: Double,
        dt: Double
    ) -> Double {
        let standardPower = 0.5 * standardAirDensityKgM3 * cdArea * speedMps * speedMps * speedMps
        let airSpeed = max(0.0, speedMps + headwindMps)
        let actualPower = 0.5 * airDensity * cdArea * airSpeed * airSpeed * speedMps
        return (actualPower - standardPower) * dt
    }

    /// 勾配位置エネルギー変化を燃料消費量（L）へ換算します。
    ///
    /// 責務: 登坂獲得標高と降坂位置エネルギーの一部回収差分から燃料負荷を算出します。
    private static func computeGradeFuelLossLiters(
        elevation: DrivingBehaviorElevationAnalyzer.SessionElevationSummary,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> Double {
        let netMeters = elevation.elevationGainMeters - downhillRecoveryFactor * elevation.elevationLossMeters
        let joules = configuration.vehicleMassKilograms * gravityAcceleration * netMeters
        let wheelEnergyPerLiter = gasolineLHVJoulesPerLiter * configuration.drivetrainThermalEfficiency
        return joules / wheelEnergyPerLiter
    }

    /// セッションの有効走行距離（km）を優先順位に従って解決します。
    ///
    /// 責務: 確定距離・GPS 累積距離・車速積分距離の順で正の距離を採用します。
    private static func resolveSessionDistanceKm(
        explicitDistanceKm: Double?,
        elevation: DrivingBehaviorElevationAnalyzer.SessionElevationSummary,
        integratedSpeedDistanceKm: Double
    ) -> Double {
        if let explicitDistanceKm, explicitDistanceKm.isFinite, explicitDistanceKm > 0 {
            return explicitDistanceKm
        }
        if elevation.horizontalDistanceMeters > 0 {
            return elevation.horizontalDistanceMeters / 1000.0
        }
        return integratedSpeedDistanceKm
    }

    /// 合算結果からベース理論燃費と各負荷影響量（km/L）の厳密な加法分解を構築します。
    ///
    /// 責務: `base + grade + weatherAero + coldAndIdle == actual` を満たすウォーターフォール結果を生成します。
    private static func buildResult(
        from acc: WaterfallAccumulation,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> FuelEconomyWaterfallResult {
        let actualKmPerL = acc.distanceKilometers / acc.fuelLiters
        let rawSumLoss = acc.gradeFuelLossLiters + acc.weatherAeroFuelLossLiters + acc.coldAndIdleFuelLossLiters
        let minBaseFuel = acc.fuelLiters * 0.05
        let scale: Double = (acc.fuelLiters - rawSumLoss < minBaseFuel && rawSumLoss > 0)
            ? (acc.fuelLiters - minBaseFuel) / rawSumLoss
            : 1.0

        let scaledGrade = acc.gradeFuelLossLiters * scale
        let scaledAero = acc.weatherAeroFuelLossLiters * scale
        let scaledCold = acc.coldAndIdleFuelLossLiters * scale
        let scaledSum = scaledGrade + scaledAero + scaledCold
        let baseFuel = max(minBaseFuel, acc.fuelLiters - scaledSum)
        let baseKmPerL = acc.distanceKilometers / baseFuel
        let totalImpact = actualKmPerL - baseKmPerL

        let factor = -acc.distanceKilometers / (acc.fuelLiters * baseFuel)
        let gradeImpact = factor * scaledGrade
        let aeroImpact = factor * scaledAero
        let coldImpact = totalImpact - gradeImpact - aeroImpact

        let evidence = makeEvidence(acc: acc, configuration: configuration)
        return FuelEconomyWaterfallResult(
            baseTheoreticalKmPerL: baseKmPerL,
            actualTheoreticalKmPerL: actualKmPerL,
            gradeImpactKmPerL: gradeImpact,
            weatherAeroImpactKmPerL: aeroImpact,
            coldAndIdleImpactKmPerL: coldImpact,
            totalDistanceKilometers: acc.distanceKilometers,
            totalFuelConsumedLiters: acc.fuelLiters,
            usedMeasuredEquivalenceRatio: acc.usedMeasuredLambda,
            usedElevationData: acc.usedElevation,
            usedWeatherData: acc.usedWeather,
            evidence: evidence
        )
    }

    /// 理論燃費ウォーターフォール分解の算出根拠記述モデルを生成します。
    ///
    /// 責務: 使用 PID・気象項目・λ 仮定・欠損項目の 0 補完など透明性情報を漏れなく記録します。
    private static func makeEvidence(
        acc: WaterfallAccumulation,
        configuration: DrivingBehaviorAnalysisConfiguration
    ) -> CalculationEvidenceDescriptor {
        var pids: [CalculationEvidenceDescriptor.PIDReference] = []
        if acc.usedMAF {
            pids.append(.init(request: mafRequest, label: "obd.pid.01.10.name"))
        }
        if acc.usedFuelRate {
            pids.append(.init(request: fuelRateRequest, label: "obd.pid.01.5E.name"))
        }
        if acc.usedMeasuredLambda {
            pids.append(.init(request: OBDPIDRequest(service: 0x01, pid: 0x44), label: "obd.pid.01.44.name"))
        }
        pids.append(.init(request: speedRequest, label: "obd.pid.01.0D.name"))
        pids.append(.init(request: coolantRequest, label: "obd.pid.01.05.name"))

        var weatherMetrics: [AnalysisWeatherMetricKind] = []
        if acc.usedWeather {
            weatherMetrics = [.temperatureCelsius, .humidityRatio, .pressureHectopascals, .windSpeedMetersPerSecond, .windDirectionDegrees]
        }
        var limitations: [String] = []
        if !acc.usedMeasuredLambda {
            limitations.append("当量比 λ PID（01/44 等）が未取得のため、理論空燃比（λ = 1.0, AFR 14.7）を仮定しています。")
        }
        if !acc.usedElevation {
            limitations.append("GPS 標高データが未取得のため、勾配負荷影響を 0 km/L として算出しています。")
        }
        if acc.missingAirDensity || acc.missingHeadwind {
            limitations.append("WeatherKit の空気密度または向かい風成分が一部欠損しているため、欠損項目を標準大気・無風（負荷 0）として扱っています。")
        }
        let massKg = Int(configuration.vehicleMassKilograms)
        let cdAText = String(format: "%.2f", configuration.dragCoefficientAreaSquareMeters)
        let effPercent = Int(configuration.drivetrainThermalEfficiency * 100)
        limitations.append("車両質量（\(massKg) kg）・CdA（\(cdAText) m^2）・実効効率（\(effPercent)%）を基準としたモデル推定です。")

        return CalculationEvidenceDescriptor(
            title: "analysis.driving.fuel_waterfall.evidence.title",
            usedPIDs: pids,
            usedWeatherMetrics: weatherMetrics,
            extractionConditions: [
                "1秒ウィンドウ単位で MAF（または燃料流量）と当量比 λ から理論燃料消費量を積算",
                "勾配・空力気象・冷間アイドリング損失による追加燃料消費比率で実測理論燃費との差分を配分"
            ],
            formulaExpression: "fuel_g_s = MAF / (14.7 * lambda), km_per_L = distance_km / sum(fuel_L)",
            referenceThresholds: [
                .init(label: "理論空燃比", valueText: String(format: "%.1f", configuration.stoichiometricAFR)),
                .init(label: "冷間判定水温", valueText: String(format: "< %.0f °C", configuration.coldEngineCoolantThresholdCelsius))
            ],
            sampleCount: acc.sampleCount,
            limitations: limitations
        )
    }
}
