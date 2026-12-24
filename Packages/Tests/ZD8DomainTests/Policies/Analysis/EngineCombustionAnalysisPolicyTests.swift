import Foundation
import XCTest
@testable import ZD8Domain

/// `EngineCombustionAnalysisPolicy` の物理補正・定点抽出・O2 揺らぎ比・境界異常系を検証します。
final class EngineCombustionAnalysisPolicyTests: XCTestCase {
    private let policy = EngineCombustionAnalysisPolicy()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 高温低圧・低温高圧環境における湿り空気密度補正 LTFT の補正方向と気象要因切り分けを検証します。
    ///
    /// 責務: 空気密度差に応じた理論補正符号（低密度=負補正、高密度=正補正）と `.weatherDominated` 分類を確かめます。
    func testLTFTWeatherDensityCorrectionDirectionsAndDominatedAttribution() throws {
        // 高温低圧: 密度 < 1.225 -> weatherCorrection < 0。実測 -8% は気象要因で説明可能
        let hotLowPressure = AnalysisEnvironmentSessionSummary(
            averageTemperatureCelsius: 35.0,
            averageHumidityRatio: 0.70,
            averagePressureHectopascals: 980.0
        )
        let hotResult = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: -7.5)],
            environmentSummary: hotLowPressure
        )
        let hotLTFT = hotResult.ltftAirDensity
        XCTAssertTrue(hotLTFT.isWeatherCorrected)
        XCTAssertEqual(hotLTFT.weatherCorrectedSampleCount, 1)
        XCTAssertEqual(hotLTFT.uncorrectedSampleCount, 0)
        XCTAssertLessThan(try XCTUnwrap(hotLTFT.airDensityKilogramsPerCubicMeter), 1.225)
        XCTAssertLessThan(try XCTUnwrap(hotLTFT.weatherCorrectionPercent), 0.0)
        XCTAssertGreaterThan(try XCTUnwrap(hotLTFT.correctedLTFTDeviationPercent), -5.0)
        XCTAssertEqual(hotLTFT.tendency, .weatherDominated)
        XCTAssertEqual(Set(hotLTFT.evidence.usedWeatherMetrics), [.temperatureCelsius, .pressureHectopascals, .humidityRatio])

        // 低温高圧: 密度 > 1.225 -> weatherCorrection > 0。実測 +7% は気象要因で説明可能
        let coldHighPressure = AnalysisEnvironmentSessionSummary(
            averageTemperatureCelsius: 0.0,
            averageHumidityRatio: 0.20,
            averagePressureHectopascals: 1030.0
        )
        let coldResult = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: 6.5)],
            environmentSummary: coldHighPressure
        )
        let coldLTFT = coldResult.ltftAirDensity
        XCTAssertGreaterThan(try XCTUnwrap(coldLTFT.airDensityKilogramsPerCubicMeter), 1.225)
        XCTAssertGreaterThan(try XCTUnwrap(coldLTFT.weatherCorrectionPercent), 0.0)
        XCTAssertLessThan(try XCTUnwrap(coldLTFT.correctedLTFTDeviationPercent), 5.0)
        XCTAssertEqual(coldLTFT.tendency, .weatherDominated)

        // 既知密度 1.1025 (-10.0%) と 1.3475 (+10.0%) による補正式および補正後値の厳密一致
        let exactLow = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: -7.5)],
            environmentSummary: AnalysisEnvironmentSessionSummary(airDensityKilogramsPerCubicMeter: 1.1025)
        ).ltftAirDensity
        XCTAssertEqual(try XCTUnwrap(exactLow.weatherCorrectionPercent), -10.0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(exactLow.correctedLTFTDeviationPercent), 2.5, accuracy: 1e-6)

        let exactHigh = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: 7.0)],
            environmentSummary: AnalysisEnvironmentSessionSummary(airDensityKilogramsPerCubicMeter: 1.3475)
        ).ltftAirDensity
        XCTAssertEqual(try XCTUnwrap(exactHigh.weatherCorrectionPercent), 10.0, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(exactHigh.correctedLTFTDeviationPercent), -3.0, accuracy: 1e-6)
    }

    /// LTFT の Bank1/Bank2 統合・リーン/リッチ/正常分類・気象欠損時フォールバックを検証します。
    ///
    /// 責務: 両バンク平均、補正後閾値 ±5.0% の傾向分類、および一部/全欠損時の `limitations` 記載を確かめます。
    func testLTFTBanksTendencyClassificationAndWeatherFallbacks() throws {
        let standardEnv = AnalysisEnvironmentSessionSummary(airDensityKilogramsPerCubicMeter: 1.225)

        let lean = policy.analyze(
            samples: [
                makeSample(0, service: 0x01, pid: 0x07, value: 6.0),
                makeSample(1, service: 0x01, pid: 0x09, value: 8.0)
            ],
            environmentSummary: standardEnv
        )
        XCTAssertEqual(lean.ltftAirDensity.bank1LTFTPercent, 6.0)
        XCTAssertEqual(lean.ltftAirDensity.bank2LTFTPercent, 8.0)
        XCTAssertEqual(lean.ltftAirDensity.rawLTFTPercent, 7.0)
        XCTAssertEqual(try XCTUnwrap(lean.ltftAirDensity.correctedLTFTDeviationPercent), 7.0, accuracy: 1e-9)
        XCTAssertEqual(lean.ltftAirDensity.tendency, .leanSideDeviation)
        XCTAssertTrue(lean.ltftAirDensity.evidence.usedPIDs.contains { $0.hexCode == "01/09" })

        let rich = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: -5.0)],
            environmentSummary: standardEnv
        )
        XCTAssertEqual(rich.ltftAirDensity.tendency, .richSideDeviation)

        let normal = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: 2.0)],
            environmentSummary: standardEnv
        )
        XCTAssertEqual(normal.ltftAirDensity.tendency, .withinReferenceRange)

        // 全欠損フォールバック
        let noWeather = policy.analyze(
            samples: [makeSample(0, service: 0x01, pid: 0x07, value: 3.0)],
            environmentSummary: nil
        )
        XCTAssertFalse(noWeather.ltftAirDensity.isWeatherCorrected)
        XCTAssertEqual(noWeather.ltftAirDensity.uncorrectedSampleCount, 1)
        XCTAssertNil(noWeather.ltftAirDensity.airDensityKilogramsPerCubicMeter)
        XCTAssertTrue(noWeather.ltftAirDensity.evidence.usedWeatherMetrics.isEmpty)
        XCTAssertTrue(noWeather.ltftAirDensity.evidence.limitations.contains { $0.contains("気象データ（気温・気圧・相対湿度）が欠損") })

        // 一部セッション欠損混在
        let mixed = policy.analyze(sessions: [
            EngineCombustionSessionInput(
                startedAt: baseDate,
                samples: [makeSample(0, service: 0x01, pid: 0x07, value: 2.0)],
                environmentSummary: standardEnv
            ),
            EngineCombustionSessionInput(
                startedAt: baseDate.addingTimeInterval(600),
                samples: [makeSample(1, service: 0x01, pid: 0x07, value: 4.0)],
                environmentSummary: nil
            )
        ])
        XCTAssertFalse(mixed.ltftAirDensity.isWeatherCorrected)
        XCTAssertEqual(mixed.ltftAirDensity.weatherCorrectedSampleCount, 1)
        XCTAssertEqual(mixed.ltftAirDensity.uncorrectedSampleCount, 1)
        XCTAssertTrue(mixed.ltftAirDensity.evidence.limitations.contains { $0.contains("一部セッションで気象データが欠損") })
    }

    /// 暖気後アイドリング定点観察の抽出条件・除外境界・統計値・開度フォールバックを検証します。
    ///
    /// 責務: 水温不足・走行中・高回転/開度超過を除外し、定常アイドル時の平均/標準偏差と付随指標が正しく算出されることを確かめます。
    func testWarmIdleFilteringStatisticsAndThrottleFallback() throws {
        // t=0: 水温不足 (79.9°C) -> 除外
        // t=10: 走行中 (1.1 km/h) -> 除外
        // t=20: アクセル開 (5.1%) -> 除外
        // t=30, 40, 50: 暖気後定常アイドル (750, 770, 760 rpm) -> 採用
        let samples = [
            makeSample(0, service: 0x01, pid: 0x0C, value: 800, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x05, value: 79.9, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 0),
            makeSample(3, service: 0x01, pid: 0x49, value: 0.0, offsetSec: 0),

            makeSample(4, service: 0x01, pid: 0x0C, value: 800, offsetSec: 10),
            makeSample(5, service: 0x01, pid: 0x05, value: 85.0, offsetSec: 10),
            makeSample(6, service: 0x01, pid: 0x0D, value: 1.1, offsetSec: 10),
            makeSample(7, service: 0x01, pid: 0x49, value: 0.0, offsetSec: 10),

            makeSample(8, service: 0x01, pid: 0x0C, value: 900, offsetSec: 20),
            makeSample(9, service: 0x01, pid: 0x05, value: 85.0, offsetSec: 20),
            makeSample(10, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 20),
            makeSample(11, service: 0x01, pid: 0x49, value: 5.1, offsetSec: 20),

            makeSample(12, service: 0x01, pid: 0x0C, value: 750, offsetSec: 30),
            makeSample(13, service: 0x01, pid: 0x05, value: 80.0, offsetSec: 30),
            makeSample(14, service: 0x01, pid: 0x0D, value: 1.0, offsetSec: 30),
            makeSample(15, service: 0x01, pid: 0x49, value: 5.0, offsetSec: 30),
            makeSample(16, service: 0x01, pid: 0x0B, value: 30.0, offsetSec: 30),
            makeSample(17, service: 0x01, pid: 0x0E, value: 11.0, offsetSec: 30),
            makeSample(18, service: 0x01, pid: 0x07, value: 1.5, offsetSec: 30),
            makeSample(19, service: 0x01, pid: 0x06, value: -0.5, offsetSec: 30),

            makeSample(20, service: 0x01, pid: 0x0C, value: 770, offsetSec: 40),
            makeSample(21, service: 0x01, pid: 0x05, value: 86.0, offsetSec: 40),
            makeSample(22, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 40),
            makeSample(23, service: 0x01, pid: 0x49, value: 0.0, offsetSec: 40),
            makeSample(24, service: 0x01, pid: 0x0B, value: 34.0, offsetSec: 40),
            makeSample(25, service: 0x01, pid: 0x0E, value: 13.0, offsetSec: 40),
            makeSample(26, service: 0x01, pid: 0x07, value: 2.5, offsetSec: 40),
            makeSample(27, service: 0x01, pid: 0x06, value: -1.5, offsetSec: 40),

            makeSample(28, service: 0x01, pid: 0x0C, value: 760, offsetSec: 50),
            makeSample(29, service: 0x01, pid: 0x05, value: 86.0, offsetSec: 50),
            makeSample(30, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 50),
            makeSample(31, service: 0x01, pid: 0x49, value: 0.0, offsetSec: 50),
            makeSample(32, service: 0x01, pid: 0x0B, value: 32.0, offsetSec: 50),
            makeSample(33, service: 0x01, pid: 0x0E, value: 12.0, offsetSec: 50),
            makeSample(34, service: 0x01, pid: 0x07, value: 2.0, offsetSec: 50),
            makeSample(35, service: 0x01, pid: 0x06, value: -1.0, offsetSec: 50)
        ]

        let idle = policy.analyze(samples: samples).warmIdle
        XCTAssertEqual(idle.sampleCount, 3)
        XCTAssertEqual(try XCTUnwrap(idle.averageEngineSpeedRPM), 760.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(idle.engineSpeedStandardDeviationRPM), 10.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(idle.averageIntakeManifoldPressureKPa), 32.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(idle.averageTimingAdvanceDegrees), 12.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(idle.averageLTFTPercent), 2.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(idle.averageSTFTPercent), -1.0, accuracy: 1e-9)
        XCTAssertFalse(idle.evidence.limitations.contains { $0.contains("開度 PID が一部未取得") })

        // 開度 PID 不在時はフォールバックで推定され limitations に記録される
        let noThrottle = [
            makeSample(0, service: 0x01, pid: 0x0C, value: 750, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x05, value: 88.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 0)
        ]
        let fallbackIdle = policy.analyze(samples: noThrottle).warmIdle
        XCTAssertEqual(fallbackIdle.sampleCount, 1)
        XCTAssertNil(fallbackIdle.engineSpeedStandardDeviationRPM)
        XCTAssertTrue(fallbackIdle.evidence.limitations.contains { $0.contains("開度 PID が一部未取得") })
    }

    /// 減速負圧と高負荷点火マージンの条件抽出・代替 PID フォールバック・統計算出を検証します。
    ///
    /// 責務: 減速条件（車速・回転数・開度閉）および高負荷条件（`01/04`・`01/43`）の境界が正しく動作することを確かめます。
    func testDecelerationVacuumAndHighLoadIgnitionMargin() throws {
        // 減速: t=0 は車速 5.0 境界で除外、t=10 は 01/49 閉で採用 (MAP=20)、t=20 は 01/11<=16% で採用 (MAP=26)
        // 点火マージン: t=30 は 01/04=59.9% で除外、t=40 は 01/04=60% (進角 10°)、t=50 は 01/43=75% (進角 18°)
        let samples = [
            makeSample(0, service: 0x01, pid: 0x0B, value: 22.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0D, value: 5.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x0C, value: 2000, offsetSec: 0),
            makeSample(3, service: 0x01, pid: 0x49, value: 0.0, offsetSec: 0),

            makeSample(4, service: 0x01, pid: 0x0B, value: 20.0, offsetSec: 10),
            makeSample(5, service: 0x01, pid: 0x0D, value: 40.0, offsetSec: 10),
            makeSample(6, service: 0x01, pid: 0x0C, value: 2200, offsetSec: 10),
            makeSample(7, service: 0x01, pid: 0x49, value: 2.0, offsetSec: 10),

            makeSample(8, service: 0x01, pid: 0x0B, value: 26.0, offsetSec: 20),
            makeSample(9, service: 0x01, pid: 0x0D, value: 30.0, offsetSec: 20),
            makeSample(10, service: 0x01, pid: 0x0C, value: 1200, offsetSec: 20),
            makeSample(11, service: 0x01, pid: 0x11, value: 16.0, offsetSec: 20),

            makeSample(12, service: 0x01, pid: 0x0E, value: 25.0, offsetSec: 30),
            makeSample(13, service: 0x01, pid: 0x04, value: 59.9, offsetSec: 30),

            makeSample(14, service: 0x01, pid: 0x0E, value: 10.0, offsetSec: 40),
            makeSample(15, service: 0x01, pid: 0x04, value: 60.0, offsetSec: 40),

            makeSample(16, service: 0x01, pid: 0x0E, value: 18.0, offsetSec: 50),
            makeSample(17, service: 0x01, pid: 0x43, value: 75.0, offsetSec: 50)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertEqual(result.decelerationVacuum.sampleCount, 2)
        XCTAssertEqual(result.decelerationVacuum.minimumIntakeManifoldPressureKPa, 20.0)
        XCTAssertEqual(try XCTUnwrap(result.decelerationVacuum.averageIntakeManifoldPressureKPa), 23.0, accuracy: 1e-9)

        XCTAssertEqual(result.ignitionMargin.sampleCount, 2)
        XCTAssertEqual(result.ignitionMargin.minimumTimingAdvanceDegrees, 10.0)
        XCTAssertEqual(result.ignitionMargin.maximumTimingAdvanceDegrees, 18.0)
        XCTAssertEqual(try XCTUnwrap(result.ignitionMargin.averageTimingAdvanceDegrees), 14.0, accuracy: 1e-9)
    }

    /// 相対スロットル `01/45` 単独経路と減速/高負荷の欠損・境界除外を検証します。
    ///
    /// 責務: `01/45` によるアイドル/減速判定、`rpm = 1199` 除外、開度・負荷 PID 全欠損時の安全な 0 件扱いを確かめます。
    func testRelativeThrottleFallbackAndDecelerationAndLoadExclusions() throws {
        // 相対スロットル 01/45 のみでの暖気後アイドル (<= 5.0% 採用、5.1% 除外) と減速 (<= 2.0% 採用)
        let relSamples = [
            makeSample(0, service: 0x01, pid: 0x0C, value: 750, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x05, value: 85.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 0),
            makeSample(3, service: 0x01, pid: 0x45, value: 5.0, offsetSec: 0),

            makeSample(4, service: 0x01, pid: 0x0C, value: 820, offsetSec: 10),
            makeSample(5, service: 0x01, pid: 0x05, value: 85.0, offsetSec: 10),
            makeSample(6, service: 0x01, pid: 0x0D, value: 0.0, offsetSec: 10),
            makeSample(7, service: 0x01, pid: 0x45, value: 5.1, offsetSec: 10),

            makeSample(8, service: 0x01, pid: 0x0B, value: 21.0, offsetSec: 20),
            makeSample(9, service: 0x01, pid: 0x0D, value: 45.0, offsetSec: 20),
            makeSample(10, service: 0x01, pid: 0x0C, value: 1500, offsetSec: 20),
            makeSample(11, service: 0x01, pid: 0x45, value: 2.0, offsetSec: 20),

            // rpm = 1199 -> 減速除外
            makeSample(12, service: 0x01, pid: 0x0B, value: 18.0, offsetSec: 30),
            makeSample(13, service: 0x01, pid: 0x0D, value: 45.0, offsetSec: 30),
            makeSample(14, service: 0x01, pid: 0x0C, value: 1199, offsetSec: 30),
            makeSample(15, service: 0x01, pid: 0x45, value: 0.0, offsetSec: 30)
        ]
        let relResult = policy.analyze(samples: relSamples)
        XCTAssertEqual(relResult.warmIdle.sampleCount, 1)
        XCTAssertEqual(relResult.warmIdle.averageEngineSpeedRPM, 750.0)
        XCTAssertFalse(relResult.warmIdle.evidence.limitations.contains { $0.contains("開度 PID が一部未取得") })
        XCTAssertEqual(relResult.decelerationVacuum.sampleCount, 1)
        XCTAssertEqual(relResult.decelerationVacuum.minimumIntakeManifoldPressureKPa, 21.0)

        // 開度 PID 全欠損での減速除外 + 負荷 PID (01/04, 01/43) 全欠損での点火マージン除外
        let missingGateSamples = [
            makeSample(0, service: 0x01, pid: 0x0B, value: 19.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0D, value: 50.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x0C, value: 2500, offsetSec: 0),
            makeSample(3, service: 0x01, pid: 0x0E, value: 15.0, offsetSec: 0)
        ]
        let missingResult = policy.analyze(samples: missingGateSamples)
        XCTAssertEqual(missingResult.decelerationVacuum.sampleCount, 0)
        XCTAssertNil(missingResult.decelerationVacuum.minimumIntakeManifoldPressureKPa)
        XCTAssertEqual(missingResult.ignitionMargin.sampleCount, 0)
        XCTAssertNil(missingResult.ignitionMargin.averageTimingAdvanceDegrees)
    }

    /// O2 上下流揺らぎ比の計算精度・等価比フォールバック・0 除算回避・未取得時 `nil` を検証します。
    ///
    /// 責務: 電圧優先と等価比フォールバック、上下流不足および上流標準偏差 0 時に `nil` を返す安全性を確かめます。
    func testO2FluctuationRatioEquivalenceFallbackAndZeroDivisionGuard() throws {
        // 電圧: 上流 [0.1, 0.9, 0.1, 0.9]、下流 [0.4, 0.6, 0.4, 0.6] -> 比 0.25
        let voltageSamples = [
            makeSample(0, service: 0x01, pid: 0x14, value: 0.1, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x14, value: 0.9, offsetSec: 1),
            makeSample(2, service: 0x01, pid: 0x14, value: 0.1, offsetSec: 2),
            makeSample(3, service: 0x01, pid: 0x14, value: 0.9, offsetSec: 3),
            makeSample(4, service: 0x01, pid: 0x15, value: 0.4, offsetSec: 0),
            makeSample(5, service: 0x01, pid: 0x15, value: 0.6, offsetSec: 1),
            makeSample(6, service: 0x01, pid: 0x15, value: 0.4, offsetSec: 2),
            makeSample(7, service: 0x01, pid: 0x15, value: 0.6, offsetSec: 3)
        ]
        let voltageO2 = try XCTUnwrap(policy.analyze(samples: voltageSamples).oxygenSensorFluctuation)
        XCTAssertEqual(voltageO2.signalKind, .voltage)
        XCTAssertEqual(voltageO2.fluctuationRatio, 0.25, accuracy: 1e-9)
        XCTAssertEqual(voltageO2.upstreamSampleCount, 4)
        XCTAssertEqual(voltageO2.downstreamSampleCount, 4)
        XCTAssertEqual(voltageO2.evidence.sampleCount, 4)
        XCTAssertEqual(voltageO2.evidence.usedPIDs.map(\.hexCode), ["01/14", "01/15"])

        // 電圧なし・等価比のみ -> .equivalenceRatio フォールバック
        let ratioSamples = [
            makeSample(0, service: 0x01, pid: 0x24, value: 0.95, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x24, value: 1.05, offsetSec: 1),
            makeSample(2, service: 0x01, pid: 0x25, value: 0.99, offsetSec: 0),
            makeSample(3, service: 0x01, pid: 0x25, value: 1.01, offsetSec: 1)
        ]
        let eqO2 = try XCTUnwrap(policy.analyze(samples: ratioSamples).oxygenSensorFluctuation)
        XCTAssertEqual(eqO2.signalKind, .equivalenceRatio)
        XCTAssertEqual(eqO2.fluctuationRatio, 0.2, accuracy: 1e-9)

        // 上流標準偏差 0（定数）で 0 除算を回避して nil
        let zeroUpstreamStd = [
            makeSample(0, service: 0x01, pid: 0x14, value: 0.45, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x14, value: 0.45, offsetSec: 1),
            makeSample(2, service: 0x01, pid: 0x15, value: 0.40, offsetSec: 0),
            makeSample(3, service: 0x01, pid: 0x15, value: 0.60, offsetSec: 1)
        ]
        XCTAssertNil(policy.analyze(samples: zeroUpstreamStd).oxygenSensorFluctuation)

        // 下流未取得時は nil
        let upstreamOnly = [
            makeSample(0, service: 0x01, pid: 0x14, value: 0.1, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x14, value: 0.9, offsetSec: 1)
        ]
        XCTAssertNil(policy.analyze(samples: upstreamOnly).oxygenSensorFluctuation)
    }

    /// 空配列・単一要素・非有限値・値域外・未デコード入力の安全な除外を検証します。
    ///
    /// 責務: 空および不正入力で例外や NaN を発生させず、`CalculationEvidenceDescriptor` を整合保持することを確かめます。
    func testEmptyInputNonFiniteOutOfRangeAndEvidenceIntegrity() {
        let empty = policy.analyze(sessions: [])
        XCTAssertEqual(empty.analyzedSessionCount, 0)
        XCTAssertEqual(empty.ltftAirDensity.tendency, .insufficientData)
        XCTAssertEqual(empty.ltftAirDensity.evidence.sampleCount, 0)
        XCTAssertEqual(empty.warmIdle.sampleCount, 0)
        XCTAssertEqual(empty.decelerationVacuum.sampleCount, 0)
        XCTAssertEqual(empty.ignitionMargin.sampleCount, 0)
        XCTAssertNil(empty.oxygenSensorFluctuation)
        XCTAssertFalse(empty.warmIdle.evidence.formulaExpression.isEmpty)
        XCTAssertFalse(empty.decelerationVacuum.evidence.limitations.isEmpty)

        // 非有限値・定義値域外・isDecodable=false のみ投入しても全指標 0 件扱い
        let invalidOnly = [
            SessionTelemetrySampleInput(sequence: 0, observedAt: baseDate, request: OBDPIDRequest(service: 0x01, pid: 0x07), value: .nan),
            SessionTelemetrySampleInput(sequence: 1, observedAt: baseDate, request: OBDPIDRequest(service: 0x01, pid: 0x07), value: .infinity),
            SessionTelemetrySampleInput(
                sequence: 2,
                observedAt: baseDate,
                request: OBDPIDRequest(service: 0x01, pid: 0x07),
                value: 200.0,
                minimumValue: -100.0,
                maximumValue: 99.2
            ),
            SessionTelemetrySampleInput(
                sequence: 3,
                observedAt: baseDate,
                request: OBDPIDRequest(service: 0x01, pid: 0x07),
                value: 5.0,
                isDecodable: false
            )
        ]
        let invalidResult = policy.analyze(samples: invalidOnly)
        XCTAssertEqual(invalidResult.analyzedSessionCount, 1)
        XCTAssertEqual(invalidResult.ltftAirDensity.tendency, .insufficientData)
        XCTAssertNil(invalidResult.ltftAirDensity.rawLTFTPercent)
    }

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: 指定した PID・数値・基準時刻オフセットから単一サンプルを構築します。
    private func makeSample(
        _ sequence: Int64,
        service: UInt8,
        pid: UInt16,
        value: Double,
        offsetSec: TimeInterval = 0
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSec),
            request: OBDPIDRequest(service: service, pid: pid),
            value: value
        )
    }
}
