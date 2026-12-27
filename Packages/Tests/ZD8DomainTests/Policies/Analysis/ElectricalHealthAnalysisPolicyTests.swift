import Foundation
import XCTest
@testable import ZD8Domain

/// `ElectricalHealthAnalysisPolicy` の電圧 3 ライン・気温 3 帯・電源/充電切り分け・充電収支・MIL 履歴・根拠生成を検証します。
final class ElectricalHealthAnalysisPolicyTests: XCTestCase {
    private let policy = ElectricalHealthAnalysisPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 3_000_000)

    /// 安定した UUID から `ConnectionSessionID` を生成します。
    ///
    /// 責務: 決定性テスト向けに再現可能なセッション識別子を生成します。
    private func makeSessionID(_ suffix: Int) -> ConnectionSessionID {
        let formatted = String(format: "00000000-0000-0000-0000-%012d", suffix)
        return ConnectionSessionID(rawValue: UUID(uuidString: formatted)!)
    }

    /// 1 件の電装サンプルを生成します。
    ///
    /// 責務: 基準時刻からの経過秒と各テレメトリ値を指定したサンプルを構築します。
    private func makeSample(
        offsetSeconds: TimeInterval,
        voltage: Double?,
        rpm: Double? = nil,
        speed: Double? = nil,
        coolant: Double? = nil,
        ambient: Double? = nil
    ) -> ElectricalHealthSample {
        ElectricalHealthSample(
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            controlModuleVoltageVolts: voltage,
            engineSpeedRPM: rpm,
            vehicleSpeedKilometersPerHour: speed,
            coolantTemperatureCelsius: coolant,
            ambientTemperatureCelsius: ambient
        )
    }

    /// 空配列および無効電圧サンプルのみの場合に安全な未充足結果が返ることを検証します。
    ///
    /// 責務: 0V 以下・30V 超・NaN 電圧が除外され、指標が `nil` または `.insufficientData` となることを確認します。
    func testEmptyAndInvalidVoltagesReturnInsufficientData() {
        let empty = policy.analyze(sessions: [])
        XCTAssertEqual(empty.analyzedSessionCount, 0)
        XCTAssertEqual(empty.totalValidVoltageSampleCount, 0)
        XCTAssertNil(empty.observationStabilityScore)
        XCTAssertEqual(empty.sourceTendency.batteryStatus, .insufficientData)
        XCTAssertEqual(empty.sourceTendency.alternatorStatus, .insufficientData)
        XCTAssertEqual(empty.chargingBalance.status, .insufficientData)
        XCTAssertTrue(empty.diagnosticDistanceHistory.entries.isEmpty)
        XCTAssertEqual(empty.temperatureBandSummaries.count, 3)

        let invalidSession = ElectricalHealthSessionInput(
            sessionID: makeSessionID(1),
            startedAt: baseDate,
            samples: [
                makeSample(offsetSeconds: 0, voltage: 0.0, rpm: 400),
                makeSample(offsetSeconds: 5, voltage: 31.0, rpm: 2000),
                makeSample(offsetSeconds: 10, voltage: .nan, rpm: 2000)
            ]
        )
        let invalidResult = policy.analyze(sessions: [invalidSession])
        XCTAssertEqual(invalidResult.analyzedSessionCount, 1)
        XCTAssertEqual(invalidResult.totalValidVoltageSampleCount, 0)
        XCTAssertNil(invalidResult.observationStabilityScore)
        XCTAssertNil(invalidResult.overallStartingMinimumVoltageVolts)
    }

    /// ECU 電圧 3 ライン（始動クランキング・暖気後アイドル・走行充電）と各種フォールバックを検証します。
    ///
    /// 責務: クランキング有無、暖気後アイドル優先、OBD 外気温（01/46）フォールバックが仕様通り動作することを確認します。
    func testThreeVoltageLinesExtractionAndFallbacks() {
        // Session 1: クランキングあり (t=0, rpm=300, 11.0V), 冷間アイドル (t=10, 13.8V), 暖気アイドル (t=20, coolant=75, 14.2V), 走行 (t=30, 14.4V)
        let s1 = ElectricalHealthSessionInput(
            sessionID: makeSessionID(1),
            startedAt: baseDate,
            environmentSummary: AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: 20.0),
            samples: [
                makeSample(offsetSeconds: 0, voltage: 11.0, rpm: 300, speed: 0, coolant: 25),
                makeSample(offsetSeconds: 10, voltage: 13.8, rpm: 900, speed: 0, coolant: 40),
                makeSample(offsetSeconds: 20, voltage: 14.2, rpm: 850, speed: 0, coolant: 75),
                makeSample(offsetSeconds: 30, voltage: 14.4, rpm: 2200, speed: 50, coolant: 85)
            ]
        )
        // Session 2: クランキング RPM 不在 (開始 30s 最小 11.8V 採用), 冷間アイドルのみ (13.6V), 環境要約なし -> 01/46 平均 (12°C)
        let s2 = ElectricalHealthSessionInput(
            sessionID: makeSessionID(2),
            startedAt: baseDate.addingTimeInterval(1000),
            samples: [
                makeSample(offsetSeconds: 0, voltage: 11.8, rpm: 950, speed: 0, coolant: 35, ambient: 10.0),
                makeSample(offsetSeconds: 25, voltage: 13.6, rpm: 900, speed: 0, coolant: 45, ambient: 14.0),
                makeSample(offsetSeconds: 60, voltage: 14.0, rpm: 1500, speed: 30, coolant: 80)
            ]
        )
        let result = policy.analyze(sessions: [s1, s2])
        XCTAssertEqual(result.sessionTrends.count, 2)

        let trend1 = result.sessionTrends[0]
        XCTAssertTrue(trend1.usedCrankingRPMWindow)
        XCTAssertEqual(trend1.startingMinimumVoltageVolts ?? -1, 11.0, accuracy: 1e-9)
        XCTAssertEqual(trend1.idleAverageVoltageVolts ?? -1, 14.2, accuracy: 1e-9)
        XCTAssertEqual(trend1.drivingAverageVoltageVolts ?? -1, 14.4, accuracy: 1e-9)
        XCTAssertEqual(trend1.ambientTemperatureCelsius ?? -1, 20.0, accuracy: 1e-9)

        let trend2 = result.sessionTrends[1]
        XCTAssertFalse(trend2.usedCrankingRPMWindow)
        XCTAssertEqual(trend2.startingMinimumVoltageVolts ?? -1, 11.8, accuracy: 1e-9)
        XCTAssertEqual(trend2.idleAverageVoltageVolts ?? -1, 12.7, accuracy: 1e-9) // (11.8 + 13.6) / 2
        XCTAssertEqual(trend2.ambientTemperatureCelsius ?? -1, 12.0, accuracy: 1e-9)

        XCTAssertEqual(result.overallStartingMinimumVoltageVolts ?? -1, 11.0, accuracy: 1e-9)
        XCTAssertEqual(result.overallStartingAverageVoltageVolts ?? -1, 11.4, accuracy: 1e-9)
        XCTAssertEqual(result.latestStartingMinimumVoltageVolts ?? -1, 11.8, accuracy: 1e-9)
        XCTAssertEqual(result.overallDrivingAverageVoltageVolts ?? -1, 14.2, accuracy: 1e-9)
        XCTAssertEqual(result.overallDrivingMaximumVoltageVolts ?? -1, 14.4, accuracy: 1e-9)
    }

    /// 外気温 3 帯（`<10°C`, `10..<25°C`, `>=25°C`）の境界値分類と帯別サマリー集計を検証します。
    ///
    /// 責務: 境界温度 9.9 / 10.0 / 24.9 / 25.0 °C の分類と 3 帯ごとの始動/走行電圧統計を確認します。
    func testTemperatureBandBoundariesAndSummaries() {
        XCTAssertEqual(ElectricalAmbientTemperatureBand.band(for: 9.99), .low)
        XCTAssertEqual(ElectricalAmbientTemperatureBand.band(for: 10.0), .normal)
        XCTAssertEqual(ElectricalAmbientTemperatureBand.band(for: 24.99), .normal)
        XCTAssertEqual(ElectricalAmbientTemperatureBand.band(for: 25.0), .high)
        XCTAssertNil(ElectricalAmbientTemperatureBand.band(for: nil))
        XCTAssertNil(ElectricalAmbientTemperatureBand.band(for: .nan))
        XCTAssertEqual(ElectricalAmbientTemperatureBand.low.localizationKey, "analysis.electrical.temperature_band.low")

        let sessions = [
            makeTrendSession(id: 1, offset: 0, temp: 5.0, crankV: 10.8, driveV: 14.3),
            makeTrendSession(id: 2, offset: 100, temp: 10.0, crankV: 11.4, driveV: 14.1),
            makeTrendSession(id: 3, offset: 200, temp: 24.9, crankV: 11.6, driveV: 14.0),
            makeTrendSession(id: 4, offset: 300, temp: 25.0, crankV: 11.9, driveV: 13.9)
        ]
        let result = policy.analyze(sessions: sessions)
        let byBand = Dictionary(uniqueKeysWithValues: result.temperatureBandSummaries.map { ($0.band, $0) })

        XCTAssertEqual(byBand[.low]?.sessionCount, 1)
        XCTAssertEqual(byBand[.low]?.minimumStartingVoltageVolts ?? -1, 10.8, accuracy: 1e-9)
        XCTAssertEqual(byBand[.normal]?.sessionCount, 2)
        XCTAssertEqual(byBand[.normal]?.averageStartingVoltageVolts ?? -1, 11.5, accuracy: 1e-9)
        XCTAssertEqual(byBand[.normal]?.latestStartingVoltageVolts ?? -1, 11.6, accuracy: 1e-9)
        XCTAssertEqual(byBand[.high]?.sessionCount, 1)
        XCTAssertEqual(byBand[.high]?.averageDrivingVoltageVolts ?? -1, 13.9, accuracy: 1e-9)
    }

    /// バッテリー側低下傾向とオルタネーター側低位/高位/不安定傾向が独立に観察されることを検証します。
    ///
    /// 責務: 一方の傾向異常が他方の正常判定を汚染せず、独立フラグとステータスが出力されることを確認します。
    func testBatteryVsAlternatorIndependentTendencyFlags() {
        // 1. バッテリー側のみ低下 (始動 9.8V < 10.5V、充電 14.1V 安定)
        let batteryLow = policy.analyze(sessions: [
            makeTrendSession(id: 1, offset: 0, temp: 15, crankV: 9.8, driveV: 14.1)
        ])
        XCTAssertEqual(batteryLow.sourceTendency.batteryStatus, .attentionRecommended)
        XCTAssertTrue(batteryLow.sourceTendency.isLowStartingVoltageTendencyObserved)
        XCTAssertEqual(batteryLow.sourceTendency.lowStartingVoltageSessionCount, 1)
        XCTAssertEqual(batteryLow.sourceTendency.alternatorStatus, .stable)
        XCTAssertFalse(batteryLow.sourceTendency.isLowChargingVoltageTendencyObserved)

        // 2. オルタネーター低位充電のみ (始動 11.5V 正常、充電 12.6V < 13.2V)
        let altLow = policy.analyze(sessions: [
            makeTrendSession(id: 2, offset: 0, temp: 15, crankV: 11.5, driveV: 12.6)
        ])
        XCTAssertEqual(altLow.sourceTendency.batteryStatus, .stable)
        XCTAssertEqual(altLow.sourceTendency.alternatorStatus, .attentionRecommended)
        XCTAssertTrue(altLow.sourceTendency.isLowChargingVoltageTendencyObserved)
        XCTAssertFalse(altLow.sourceTendency.isHighChargingVoltageTendencyObserved)
        XCTAssertEqual(altLow.sourceTendency.alternatorSummaryKey, "analysis.electrical.alternator_tendency.low_charging")

        // 3. オルタネーター高位充電 (充電 15.4V > 15.0V)
        let altHigh = policy.analyze(sessions: [
            makeTrendSession(id: 3, offset: 0, temp: 15, crankV: 11.5, driveV: 15.4)
        ])
        XCTAssertTrue(altHigh.sourceTendency.isHighChargingVoltageTendencyObserved)
        XCTAssertEqual(altHigh.sourceTendency.highChargingVoltageSessionCount, 1)
        XCTAssertEqual(altHigh.sourceTendency.alternatorSummaryKey, "analysis.electrical.alternator_tendency.high_charging")

        // 4. 適正帯内の変動幅拡大 (13.3V と 14.9V, spread = 1.6 >= 1.5V)
        let altUnstable = policy.analyze(sessions: [
            ElectricalHealthSessionInput(sessionID: makeSessionID(4), startedAt: baseDate, samples: [
                makeSample(offsetSeconds: 0, voltage: 11.5, rpm: 300),
                makeSample(offsetSeconds: 20, voltage: 13.3, rpm: 2000, speed: 40),
                makeSample(offsetSeconds: 30, voltage: 14.9, rpm: 2200, speed: 50)
            ])
        ])
        XCTAssertTrue(altUnstable.sourceTendency.isChargingVoltageUnstableTendencyObserved)
        XCTAssertEqual(altUnstable.sourceTendency.alternatorSummaryKey, "analysis.electrical.alternator_tendency.unstable")

        // 5. isHigh && isLow && isUnstable 複合時は high_charging が最優先、isLow && isUnstable 時は low_charging が優先
        let highAndLow = policy.analyze(sessions: [
            makeTrendSession(id: 5, offset: 0, temp: 15, crankV: 11.5, driveV: 12.4),
            makeTrendSession(id: 6, offset: 100, temp: 15, crankV: 11.5, driveV: 15.4)
        ])
        XCTAssertTrue(highAndLow.sourceTendency.isHighChargingVoltageTendencyObserved)
        XCTAssertTrue(highAndLow.sourceTendency.isLowChargingVoltageTendencyObserved)
        XCTAssertTrue(highAndLow.sourceTendency.isChargingVoltageUnstableTendencyObserved)
        XCTAssertEqual(highAndLow.sourceTendency.alternatorSummaryKey, "analysis.electrical.alternator_tendency.high_charging")

        let lowAndUnstable = policy.analyze(sessions: [
            makeTrendSession(id: 7, offset: 0, temp: 15, crankV: 11.5, driveV: 12.4),
            makeTrendSession(id: 8, offset: 100, temp: 15, crankV: 11.5, driveV: 14.2)
        ])
        XCTAssertTrue(lowAndUnstable.sourceTendency.isLowChargingVoltageTendencyObserved)
        XCTAssertTrue(lowAndUnstable.sourceTendency.isChargingVoltageUnstableTendencyObserved)
        XCTAssertEqual(lowAndUnstable.sourceTendency.alternatorSummaryKey, "analysis.electrical.alternator_tendency.low_charging")
    }

    /// 充電収支バランス（適正充電時間比率・短距離トリップ比率・フォールバック）と安定指標減点を検証します。
    ///
    /// 責務: 距離・終了時刻・サンプル時間幅の各短距離判定と 65/35 加重バランススコア、減点計算を確認します。
    func testChargingBalanceAndStabilityScorePenalties() {
        // Session 1: 短距離 (3km < 5km)、全区間適正充電 14.0V (0->10s, dt=10s)
        let s1 = ElectricalHealthSessionInput(
            sessionID: makeSessionID(1),
            startedAt: baseDate,
            distanceKilometers: 3.0,
            samples: [
                makeSample(offsetSeconds: 0, voltage: 14.0, rpm: 400),
                makeSample(offsetSeconds: 10, voltage: 14.0, rpm: 2000, speed: 50)
            ]
        )
        // Session 2: 距離 nil -> endedAt 差 900s (>= 600s 長距離)、始動 10.0V・走行 12.3V (0->10s, dt=10s)
        let s2 = ElectricalHealthSessionInput(
            sessionID: makeSessionID(2),
            startedAt: baseDate.addingTimeInterval(2000),
            endedAt: baseDate.addingTimeInterval(2900),
            samples: [
                makeSample(offsetSeconds: 2000, voltage: 10.0, rpm: 400),
                makeSample(offsetSeconds: 2010, voltage: 12.3, rpm: 2000, speed: 50)
            ],
            milOnDistanceKilometers: 15.0
        )
        let res = policy.analyze(sessions: [s1, s2])
        let balance = res.chargingBalance

        XCTAssertEqual(balance.evaluatedTripCount, 2)
        XCTAssertEqual(balance.shortTripCount, 1)
        XCTAssertEqual(balance.shortTripRatio ?? -1, 0.5, accuracy: 1e-9)
        XCTAssertEqual(balance.totalObservedDurationSeconds, 20.0, accuracy: 1e-9)
        XCTAssertEqual(balance.adequateChargingDurationSeconds, 10.0, accuracy: 1e-9)
        XCTAssertEqual(balance.adequateChargingTimeRatio ?? -1, 0.5, accuracy: 1e-9)
        // balanceScore = 0.5 * 65 + (1 - 0.5) * 35 = 50.0 (< 70 -> .lowRecoveryTendency)
        XCTAssertEqual(balance.balanceScore ?? -1, 50.0, accuracy: 1e-9)
        XCTAssertEqual(balance.status, .lowRecoveryTendency)
        // 減点: startingMin(10.0) -> 10.0, drivingAvg(13.15) -> 1.25, adequateRatio(0.5) -> 5.0, MIL -> 15.0 => 68.75
        XCTAssertEqual(res.observationStabilityScore ?? -1, 68.75, accuracy: 1e-9)

        // 単一サンプル（時間幅 0s）時のサンプル比率フォールバック + 安定判定 (.balanced)
        let balancedSingle = policy.analyze(sessions: [
            ElectricalHealthSessionInput(
                sessionID: makeSessionID(3),
                startedAt: baseDate,
                distanceKilometers: 12.0,
                samples: [makeSample(offsetSeconds: 0, voltage: 14.2, rpm: 2000, speed: 60)]
            )
        ])
        XCTAssertEqual(balancedSingle.chargingBalance.adequateChargingTimeRatio ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(balancedSingle.chargingBalance.balanceScore ?? -1, 100.0, accuracy: 1e-9)
        XCTAssertEqual(balancedSingle.chargingBalance.status, .balanced)
        XCTAssertEqual(balancedSingle.observationStabilityScore ?? -1, 100.0, accuracy: 1e-9)
    }

    /// 充電収支バランスの片側入力フォールバックと高電圧・高短距離比率減点を検証します。
    ///
    /// 責務: サンプル時間幅ベースの短距離判定、距離のみ/電圧のみ入力時のスコア算出、高電圧減点を確認します。
    func testChargingBalanceSingleSideFallbacksAndHighVoltagePenalty() {
        // 1. 距離のみあり・電圧なし -> (nil, short?) 分岐
        let distanceOnly = policy.analyze(sessions: [
            ElectricalHealthSessionInput(sessionID: makeSessionID(10), startedAt: baseDate, distanceKilometers: 2.0)
        ])
        XCTAssertEqual(distanceOnly.chargingBalance.shortTripRatio ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(distanceOnly.chargingBalance.balanceScore ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertEqual(distanceOnly.chargingBalance.status, .lowRecoveryTendency)

        // 2. endedAt/distance なしで 2 サンプル (100s < 600s -> shortTripRatio 1.0 > 0.60)、かつ 15.4V で高電圧減点
        let shortWithHighV = policy.analyze(sessions: [
            ElectricalHealthSessionInput(
                sessionID: makeSessionID(11),
                startedAt: baseDate,
                samples: [
                    makeSample(offsetSeconds: 0, voltage: 11.5, rpm: 300),
                    makeSample(offsetSeconds: 100, voltage: 15.4, rpm: 2200, speed: 60)
                ]
            )
        ])
        XCTAssertEqual(shortWithHighV.chargingBalance.shortTripRatio ?? -1, 1.0, accuracy: 1e-9)
        // 減点: drivingMax(15.4 > 15.0) -> 10.0, adequateRatio(0.0 < 0.70) -> 15.0, shortRatio(1.0 > 0.60) -> 10.0 => 65.0
        XCTAssertEqual(shortWithHighV.observationStabilityScore ?? -1, 65.0, accuracy: 1e-9)

        // 3. 距離・終了時刻ともになし + 単一適正充電サンプル -> (charging?, nil) 分岐
        let voltageOnly = policy.analyze(sessions: [
            ElectricalHealthSessionInput(
                sessionID: makeSessionID(12),
                startedAt: baseDate,
                samples: [makeSample(offsetSeconds: 0, voltage: 14.0, rpm: 2000, speed: 50)]
            )
        ])
        XCTAssertNil(voltageOnly.chargingBalance.shortTripRatio)
        let expectedScore = (voltageOnly.chargingBalance.adequateChargingTimeRatio ?? -1) * 100.0
        XCTAssertEqual(voltageOnly.chargingBalance.adequateChargingTimeRatio ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(voltageOnly.chargingBalance.balanceScore ?? -1, expectedScore, accuracy: 1e-9)
    }

    /// MIL 点灯距離（`01/21`）および DTC 消去後距離（`01/31`）履歴の欠測区別と同刻決定性を検証します。
    ///
    /// 責務: `nil` と `0 km` の区別、不正値除外、最新/最大集計、同刻 `sessionID` 順決定性を確認します。
    func testDiagnosticDistanceHistoryAndSameTimestampDeterminism() {
        let id1 = makeSessionID(1)
        let id2 = makeSessionID(2)
        let id3 = makeSessionID(3)

        let s1 = ElectricalHealthSessionInput(
            sessionID: id1,
            startedAt: baseDate,
            samples: [makeSample(offsetSeconds: 0, voltage: 11.4, rpm: 350)],
            milOnDistanceKilometers: 0.0,
            distanceSinceCodesClearedKilometers: nil
        )
        let s2 = ElectricalHealthSessionInput(
            sessionID: id2,
            startedAt: baseDate,
            samples: [makeSample(offsetSeconds: 0, voltage: 11.9, rpm: 350)],
            milOnDistanceKilometers: 42.5,
            distanceSinceCodesClearedKilometers: 120.0
        )
        let s3 = ElectricalHealthSessionInput(
            sessionID: id3,
            startedAt: baseDate.addingTimeInterval(500),
            milOnDistanceKilometers: -5.0, // 無効負値は除外
            distanceSinceCodesClearedKilometers: 200.0
        )

        let resForward = policy.analyze(sessions: [s1, s2, s3])
        let resReversed = policy.analyze(sessions: [s3, s2, s1])
        XCTAssertEqual(resForward, resReversed)

        let history = resForward.diagnosticDistanceHistory
        XCTAssertEqual(history.entries.count, 3)
        XCTAssertNil(history.entries[0].distanceSinceCodesClearedKilometers)
        XCTAssertEqual(history.latestMILOnDistanceKilometers ?? -1, 42.5, accuracy: 1e-9)
        XCTAssertEqual(history.maximumMILOnDistanceKilometers ?? -1, 42.5, accuracy: 1e-9)
        XCTAssertEqual(history.latestDistanceSinceCodesClearedKilometers ?? -1, 200.0, accuracy: 1e-9)
        XCTAssertTrue(history.hasPositiveMILOnDistance)

        let zeroOnly = policy.analyze(sessions: [s1])
        XCTAssertFalse(zeroOnly.diagnosticDistanceHistory.hasPositiveMILOnDistance)
        XCTAssertEqual(zeroOnly.diagnosticDistanceHistory.latestMILOnDistanceKilometers ?? -1, 0.0, accuracy: 1e-9)
    }

    /// 算出根拠の PID ラベル体系（`obd.pid.01.*`）およびカスタムパラメータの動的反映を検証します。
    ///
    /// 責務: 4 カードの根拠 PID ラベル体系と、カスタムしきい値が式・抽出条件・しきい値表に反映されることを確認します。
    func testEvidencePIDLabelsAndCustomParametersReflection() {
        let customPolicy = ElectricalHealthAnalysisPolicy(
            startupWindowSeconds: 45.0,
            crankingMaxRPM: 750.0,
            idleMaxRPM: 950.0,
            drivingMinRPM: 1500.0,
            drivingMinSpeedKilometersPerHour: 15.0,
            lowStartingVoltageThresholdVolts: 11.2,
            adequateChargingMinVolts: 13.5,
            adequateChargingMaxVolts: 14.8,
            shortTripDistanceThresholdKilometers: 7.5,
            shortTripDurationThresholdSeconds: 900.0,
            maxSampleGapSeconds: 8.0
        )
        let result = customPolicy.analyze(sessions: [
            makeTrendSession(id: 1, offset: 0, temp: 20, crankV: 11.1, driveV: 14.0)
        ])

        let allEvidences = [
            result.evidences.voltageTrends,
            result.evidences.sourceIsolation,
            result.evidences.chargingBalance,
            result.evidences.diagnosticDistance
        ]
        for evidence in allEvidences {
            XCTAssertFalse(evidence.usedPIDs.isEmpty)
            XCTAssertTrue(evidence.usedPIDs.allSatisfy { $0.label.hasPrefix("obd.pid.01.") })
        }
        XCTAssertEqual(result.evidences.voltageTrends.usedPIDs.map(\.hexCode), ["01/42", "01/0C", "01/0D", "01/05", "01/46"])
        XCTAssertEqual(result.evidences.diagnosticDistance.usedPIDs.map(\.hexCode), ["01/21", "01/31"])

        // カスタムパラメータの動的反映確認
        XCTAssertTrue(result.evidences.voltageTrends.extractionConditions.contains { $0.contains("750") && $0.contains("45") })
        XCTAssertTrue(result.evidences.voltageTrends.extractionConditions.contains { $0.contains("950") })
        XCTAssertTrue(result.evidences.voltageTrends.extractionConditions.contains { $0.contains("1500") && $0.contains("15") })
        XCTAssertTrue(result.evidences.sourceIsolation.formulaExpression.contains("11.2"))
        XCTAssertTrue(result.evidences.sourceIsolation.formulaExpression.contains("13.5"))
        XCTAssertTrue(result.evidences.sourceIsolation.formulaExpression.contains("14.8"))
        XCTAssertTrue(result.evidences.chargingBalance.extractionConditions.contains { $0.contains("8秒") && $0.contains("13.5 - 14.8 V") })
        XCTAssertTrue(result.evidences.chargingBalance.extractionConditions.contains { $0.contains("7.5 km") && $0.contains("15 分") })
        XCTAssertTrue(result.evidences.chargingBalance.referenceThresholds.contains { $0.valueText == "13.5 - 14.8 V" })
    }

    /// `adaptiveGapProfile` 明示指定時の適応ギャップ解決と明示 `maxSampleGapSeconds` 最優先を検証します。
    ///
    /// 責務: 固定値併記時は明示上限が優先され、`nil` 時は最粗セッション実測間隔またはプロファイル既定上限が適用されることを確認します。
    func testAdaptiveGapProfileResolutionAndExplicitMaxGapPrecedence() {
        // 1. 明示 maxSampleGapSeconds (8.0) + adaptiveGapProfile 併記 -> 8.0s が最優先 (各区間が上限 8s でキャップされ 8*4 = 32s)
        let explicitBeatsAdaptive = ElectricalHealthAnalysisPolicy(
            maxSampleGapSeconds: 8.0,
            adaptiveGapProfile: .slowThermalOrState
        )
        let coarseSession = ElectricalHealthSessionInput(
            sessionID: makeSessionID(20),
            startedAt: baseDate,
            distanceKilometers: 10.0,
            samples: [0, 20, 40, 60, 120].map { makeSample(offsetSeconds: $0, voltage: 14.0, rpm: 2000, speed: 50) }
        )
        let explicitRes = explicitBeatsAdaptive.analyze(sessions: [coarseSession])
        XCTAssertEqual(explicitRes.chargingBalance.totalObservedDurationSeconds, 32.0, accuracy: 1e-9)
        XCTAssertTrue(explicitRes.evidences.chargingBalance.extractionConditions.contains { $0.contains("8秒") })

        // 2. maxSampleGapSeconds == nil + .slowThermalOrState -> median=20s => maxGap=50s (60s 区間は 50s でキャップ)
        let adaptivePolicy = ElectricalHealthAnalysisPolicy(adaptiveGapProfile: .slowThermalOrState)
        let denseSession = ElectricalHealthSessionInput(
            sessionID: makeSessionID(21),
            startedAt: baseDate.addingTimeInterval(500),
            distanceKilometers: 10.0,
            samples: [0, 5, 10].map { makeSample(offsetSeconds: $0, voltage: 14.0, rpm: 2000, speed: 50) }
        )
        let adaptiveRes = adaptivePolicy.analyze(sessions: [denseSession, coarseSession])
        // dense: 5+5=10s, coarse: 20+20+20+50=110s => 合計 120s
        XCTAssertEqual(adaptiveRes.chargingBalance.totalObservedDurationSeconds, 120.0, accuracy: 1e-9)
        XCTAssertTrue(adaptiveRes.evidences.chargingBalance.extractionConditions.contains { $0.contains("50秒") })

        // 3. 1点のみ（ギャップ計測不能）時はプロファイル既定上限 (.slowThermalOrState: 5s / .highFrequencyControl: 8s)
        let singleSample = [ElectricalHealthSessionInput(
            sessionID: makeSessionID(22),
            startedAt: baseDate,
            samples: [makeSample(offsetSeconds: 0, voltage: 14.0, rpm: 2000, speed: 50)]
        )]
        let slowFallback = adaptivePolicy.analyze(sessions: singleSample)
        let highFreqFallback = ElectricalHealthAnalysisPolicy(adaptiveGapProfile: .highFrequencyControl)
            .analyze(sessions: singleSample)
        let defaultFallback = ElectricalHealthAnalysisPolicy().analyze(sessions: singleSample)
        XCTAssertTrue(slowFallback.evidences.chargingBalance.extractionConditions.contains { $0.contains("5秒") })
        XCTAssertTrue(highFreqFallback.evidences.chargingBalance.extractionConditions.contains { $0.contains("8秒") })
        XCTAssertTrue(defaultFallback.evidences.chargingBalance.extractionConditions.contains { $0.contains("10秒") })
    }

    /// 始動・走行サンプルのみを含む簡易セッションを生成します。
    ///
    /// 責務: 温度帯や傾向切り分けテスト用の定型セッション入力を構築します。
    private func makeTrendSession(
        id: Int,
        offset: TimeInterval,
        temp: Double,
        crankV: Double,
        driveV: Double
    ) -> ElectricalHealthSessionInput {
        ElectricalHealthSessionInput(
            sessionID: makeSessionID(id),
            startedAt: baseDate.addingTimeInterval(offset),
            distanceKilometers: 10.0,
            environmentSummary: AnalysisEnvironmentSessionSummary(averageTemperatureCelsius: temp),
            samples: [
                makeSample(offsetSeconds: offset, voltage: crankV, rpm: 350, speed: 0),
                makeSample(offsetSeconds: offset + 20, voltage: driveV, rpm: 2000, speed: 50)
            ]
        )
    }
}
