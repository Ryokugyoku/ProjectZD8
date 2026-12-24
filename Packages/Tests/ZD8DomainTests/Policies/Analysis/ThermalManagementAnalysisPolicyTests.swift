import Foundation
import XCTest
@testable import ZD8Domain

/// `ThermalManagementAnalysisPolicy` と `ThermalCoolingRecoveryPolicy` の物理解析・しきい値正規化・境界条件を検証します。
final class ThermalManagementAnalysisPolicyTests: XCTestCase {
    private let policy = ThermalManagementAnalysisPolicy()
    private let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

    /// 油温 `01/5C` の 3 帯域滞在時間・比率・熱負荷指数、および `01/5C` 不在時の `nil` 返却を検証します。
    ///
    /// 責務: 信頼区間に基づく帯別滞在時間・比率・指数 0〜100 の計算精度と、油温欠損時の安全な `nil` を確かめます。
    func testOilThermalLoadBandsHeatIndexAndMissingOilNil() throws {
        // 01/5C 不在時は nil
        let noOil = policy.analyze(samples: [makeSample(0, service: 0x01, pid: 0x05, value: 90.0, offsetSec: 0)])
        XCTAssertNil(noOil.oilThermalLoad)

        // 標準しきい値 (115 / 125): t=0(100°C, dt=5s->通常), t=5(115°C, dt=5s->注意), t=10(130°C, dt=5s->高負荷), t=15(130°C, 末尾dt=0)
        // さらに t=45 にギャップ 30s を置いて通信途絶区間が 0s 扱いになることも確認
        let samples = [
            makeSample(0, service: 0x01, pid: 0x5C, value: 100.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x5C, value: 115.0, offsetSec: 5),
            makeSample(2, service: 0x01, pid: 0x5C, value: 130.0, offsetSec: 10),
            makeSample(3, service: 0x01, pid: 0x5C, value: 130.0, offsetSec: 15),
            makeSample(4, service: 0x01, pid: 0x5C, value: 105.0, offsetSec: 45)
        ]
        let obs = try XCTUnwrap(policy.analyze(samples: samples).oilThermalLoad)
        XCTAssertEqual(obs.normalDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(obs.warningDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(obs.severeDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(obs.totalObservedDurationSeconds, 15.0, accuracy: 1e-9)
        XCTAssertEqual(obs.normalRatio, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(obs.warningRatio, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(obs.severeRatio, 1.0 / 3.0, accuracy: 1e-6)
        XCTAssertEqual(obs.maximumOilTemperatureCelsius, 130.0)
        XCTAssertEqual(obs.averageOilTemperatureCelsius, 116.0, accuracy: 1e-9)
        XCTAssertTrue((0.0...100.0).contains(obs.cumulativeHeatLoadIndex))
        // ratioScore = (40 + 100)/3 = 46.6666667, peakScore = ((130-115)/20)*100 = 75.0 -> 46.6666667*0.65 + 75.0*0.35 = 56.5833333
        XCTAssertEqual(obs.cumulativeHeatLoadIndex, 56.583333333333336, accuracy: 1e-6)
        XCTAssertEqual(obs.sampleCount, 5)
        XCTAssertEqual(obs.evidence.usedPIDs.map(\.hexCode), ["01/5C"])

        // 単一油温サンプルでも件数比率と指数が破綻しないこと
        let singleObs = try XCTUnwrap(
            policy.analyze(samples: [makeSample(0, service: 0x01, pid: 0x5C, value: 120.0, offsetSec: 0)]).oilThermalLoad
        )
        XCTAssertEqual(singleObs.totalObservedDurationSeconds, 0.0)
        XCTAssertEqual(singleObs.warningRatio, 1.0, accuracy: 1e-9)
    }

    /// カスタム `OilThermalThresholdProfile` 適用および逆転/NaN しきい値の正規化を検証します。
    ///
    /// 責務: カスタム境界値が帯域分類へ反映され、逆転や非有限値を与えても安全に昇順・有限値へ補正されることを確かめます。
    func testCustomOilProfileAndThresholdNormalization() throws {
        let lowVis = OilThermalThresholdProfile.preset(for: .lowViscosity)
        let samples = [
            makeSample(0, service: 0x01, pid: 0x5C, value: 112.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x5C, value: 122.0, offsetSec: 5)
        ]
        let lowVisResult = policy.analyze(samples: samples, oilProfile: lowVis)
        XCTAssertEqual(lowVisResult.appliedProfile, lowVis)
        let obs = try XCTUnwrap(lowVisResult.oilThermalLoad)
        XCTAssertEqual(obs.warningTemperatureCelsius, 110.0)
        XCTAssertEqual(obs.severeTemperatureCelsius, 120.0)
        XCTAssertEqual(obs.warningDurationSeconds, 5.0, accuracy: 1e-9)

        // 逆転 (warning=130 > severe=110) と NaN の正規化
        let inverted = OilThermalThresholdProfile(
            warningTemperatureCelsius: 130.0,
            severeTemperatureCelsius: 110.0,
            coldRunThresholdCelsius: .nan,
            sourcePresetKind: .custom
        )
        let normalizedResult = policy.analyze(samples: samples, oilProfile: inverted)
        XCTAssertEqual(normalizedResult.appliedProfile.warningTemperatureCelsius, 110.0)
        XCTAssertEqual(normalizedResult.appliedProfile.severeTemperatureCelsius, 130.0)
        XCTAssertEqual(
            normalizedResult.appliedProfile.coldRunThresholdCelsius,
            OilThermalThresholdProfile.standard.coldRunThresholdCelsius
        )
        XCTAssertEqual(normalizedResult.appliedProfile.sourcePresetKind, .custom)

        // warning / severe に NaN / infinity を与えた場合の .standard フォールバック
        let nanProfile = OilThermalThresholdProfile(
            warningTemperatureCelsius: .nan,
            severeTemperatureCelsius: .infinity,
            coldRunThresholdCelsius: 60.0,
            sourcePresetKind: .custom
        )
        let nanNormalized = policy.analyze(samples: samples, oilProfile: nanProfile).appliedProfile
        XCTAssertEqual(nanNormalized.warningTemperatureCelsius, OilThermalThresholdProfile.standard.warningTemperatureCelsius)
        XCTAssertEqual(nanNormalized.severeTemperatureCelsius, OilThermalThresholdProfile.standard.severeTemperatureCelsius)
        XCTAssertEqual(nanNormalized.coldRunThresholdCelsius, 60.0)
    }

    /// 未暖気高回転/高負荷イベントの回数・継続時間・ピーク値・水温フォールバック・負荷アンカーを検証します。
    ///
    /// 責務: 10 秒以内の連続判定、途切れによる複数イベント分離、および `01/05` 代替時の `limitations` 記録を確かめます。
    func testColdRunStressEventsDurationPeaksAndFallbacks() throws {
        // イベント1: t=0 (4000 rpm, load=30), t=5 (3600 rpm, load=70) -> 継続 5s, 1イベント
        // 非該当: t=8 (2000 rpm, load=20)
        // イベント2: t=12 (2000 rpm, load=65, 負荷条件) -> 別イベント
        // 暖気済除外: t=16 (油温 70°C, 5000 rpm)
        let samples = [
            makeSample(0, service: 0x01, pid: 0x5C, value: 45.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0C, value: 4000.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x04, value: 30.0, offsetSec: 0),

            makeSample(3, service: 0x01, pid: 0x5C, value: 50.0, offsetSec: 5),
            makeSample(4, service: 0x01, pid: 0x0C, value: 3600.0, offsetSec: 5),
            makeSample(5, service: 0x01, pid: 0x04, value: 70.0, offsetSec: 5),

            makeSample(6, service: 0x01, pid: 0x5C, value: 55.0, offsetSec: 8),
            makeSample(7, service: 0x01, pid: 0x0C, value: 2000.0, offsetSec: 8),
            makeSample(8, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 8),

            makeSample(9, service: 0x01, pid: 0x5C, value: 60.0, offsetSec: 12),
            makeSample(10, service: 0x01, pid: 0x0C, value: 2000.0, offsetSec: 12),
            makeSample(11, service: 0x01, pid: 0x04, value: 65.0, offsetSec: 12),

            makeSample(12, service: 0x01, pid: 0x5C, value: 70.0, offsetSec: 16),
            makeSample(13, service: 0x01, pid: 0x0C, value: 5000.0, offsetSec: 16),
            makeSample(14, service: 0x01, pid: 0x04, value: 85.0, offsetSec: 16)
        ]

        let coldRun = policy.analyze(samples: samples).coldRunStress
        XCTAssertEqual(coldRun.eventCount, 2)
        XCTAssertEqual(coldRun.totalDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(coldRun.maximumEngineSpeedRPM, 4000.0)
        XCTAssertEqual(coldRun.maximumEngineLoadPercent, 70.0)
        XCTAssertEqual(coldRun.sampleCount, 5)
        XCTAssertEqual(coldRun.matchedSampleCount, 3)

        // 01/5C と 01/0C 不在時、01/05 と 01/04 による代替評価
        let fallbackSamples = [
            makeSample(0, service: 0x01, pid: 0x05, value: 50.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x04, value: 62.0, offsetSec: 0)
        ]
        let fallbackObs = policy.analyze(samples: fallbackSamples).coldRunStress
        XCTAssertEqual(fallbackObs.eventCount, 1)
        XCTAssertNil(fallbackObs.maximumEngineSpeedRPM)
        XCTAssertEqual(fallbackObs.maximumEngineLoadPercent, 62.0)
        XCTAssertTrue(fallbackObs.evidence.limitations.contains { $0.contains("冷却水温 (01/05) を代替温度") })
    }

    /// 冷却リカバリーの温度降下速度（°C/min）・継続時間不足除外・再加速区切りを検証します。
    ///
    /// 責務: 高負荷後の低負荷 15 秒以上区間で降下速度が算出され、15 秒未満や再加速中断は除外されることを確かめます。
    func testCoolingRecoveryDropRatesShortDurationExclusionAndOilAbsence() throws {
        // t=0: 高負荷トリガー (load=70, coolant=96, oil=116)
        // t=10,20,30,40: 低負荷回復 (load=20, coolant 96->93 [30s=0.5m -> 6.0 °C/min], oil 116->114 [4.0 °C/min])
        // t=50: 再加速 (load=60)
        // t=60, 70: 回復区間 10s (<15s) 後に t=75 で再加速 (load=60) -> 2つ目は除外
        let samples = [
            makeSample(0, service: 0x01, pid: 0x05, value: 96.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x5C, value: 116.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x04, value: 70.0, offsetSec: 0),

            makeSample(3, service: 0x01, pid: 0x05, value: 96.0, offsetSec: 10),
            makeSample(4, service: 0x01, pid: 0x5C, value: 116.0, offsetSec: 10),
            makeSample(5, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 10),

            makeSample(6, service: 0x01, pid: 0x05, value: 95.0, offsetSec: 20),
            makeSample(7, service: 0x01, pid: 0x5C, value: 115.0, offsetSec: 20),
            makeSample(8, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 20),

            makeSample(9, service: 0x01, pid: 0x05, value: 94.0, offsetSec: 30),
            makeSample(10, service: 0x01, pid: 0x5C, value: 114.5, offsetSec: 30),
            makeSample(11, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 30),

            makeSample(12, service: 0x01, pid: 0x05, value: 93.0, offsetSec: 40),
            makeSample(13, service: 0x01, pid: 0x5C, value: 114.0, offsetSec: 40),
            makeSample(14, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 40),

            makeSample(15, service: 0x01, pid: 0x05, value: 95.0, offsetSec: 50),
            makeSample(16, service: 0x01, pid: 0x5C, value: 115.0, offsetSec: 50),
            makeSample(17, service: 0x01, pid: 0x04, value: 60.0, offsetSec: 50),

            makeSample(18, service: 0x01, pid: 0x05, value: 95.0, offsetSec: 60),
            makeSample(19, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 60),

            makeSample(20, service: 0x01, pid: 0x05, value: 94.0, offsetSec: 70),
            makeSample(21, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 70),

            makeSample(22, service: 0x01, pid: 0x05, value: 94.0, offsetSec: 75),
            makeSample(23, service: 0x01, pid: 0x04, value: 60.0, offsetSec: 75)
        ]

        let recovery = policy.analyze(samples: samples).coolingRecovery
        XCTAssertEqual(recovery.recoveryEpisodeCount, 1)
        XCTAssertEqual(recovery.sampleCount, 4)
        XCTAssertEqual(try XCTUnwrap(recovery.averageCoolantDropRateCelsiusPerMinute), 6.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(recovery.maximumCoolantDropRateCelsiusPerMinute), 6.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(recovery.averageOilDropRateCelsiusPerMinute), 4.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(recovery.maximumOilDropRateCelsiusPerMinute), 4.0, accuracy: 1e-9)

        // 油温なし、経過時間 14 秒 (<15秒) のみの場合は episodeCount == 0
        let tooShort = [
            makeSample(0, service: 0x01, pid: 0x05, value: 99.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x04, value: 65.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x05, value: 98.0, offsetSec: 5),
            makeSample(3, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 5),
            makeSample(4, service: 0x01, pid: 0x05, value: 96.0, offsetSec: 19),
            makeSample(5, service: 0x01, pid: 0x04, value: 20.0, offsetSec: 19)
        ]
        let shortRecovery = policy.analyze(samples: tooShort).coolingRecovery
        XCTAssertEqual(shortRecovery.recoveryEpisodeCount, 0)
        XCTAssertNil(shortRecovery.averageCoolantDropRateCelsiusPerMinute)
        XCTAssertNil(shortRecovery.averageOilDropRateCelsiusPerMinute)
    }

    /// 負荷 `01/04`・油温 `01/5C` なしでの RPM ベース冷却リカバリーおよびセッション末尾終了区間を検証します。
    ///
    /// 責務: `01/0C` 代替のトリガー・低負荷・再加速区切り、セッション末尾確定、および油温不在時 `nil` を確かめます。
    func testCoolingRecoveryRPMOnlyOilAbsentAndSessionEndEpisode() throws {
        // ep1: t=0(rpm=3600) -> t=5,15,25(rpm=1800, coolant 95->93 [20s -> 6.0°C/min]) -> t=30(rpm=3600で区切り＆再トリガー)
        // ep2: t=35,45,55(rpm=1800, coolant 96->93 [20s -> 9.0°C/min]) -> セッション末尾で確定
        let samples = [
            makeSample(0, service: 0x01, pid: 0x05, value: 95.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0C, value: 3600.0, offsetSec: 0),

            makeSample(2, service: 0x01, pid: 0x05, value: 95.0, offsetSec: 5),
            makeSample(3, service: 0x01, pid: 0x0C, value: 1800.0, offsetSec: 5),
            makeSample(4, service: 0x01, pid: 0x05, value: 94.0, offsetSec: 15),
            makeSample(5, service: 0x01, pid: 0x0C, value: 1800.0, offsetSec: 15),
            makeSample(6, service: 0x01, pid: 0x05, value: 93.0, offsetSec: 25),
            makeSample(7, service: 0x01, pid: 0x0C, value: 1800.0, offsetSec: 25),

            makeSample(8, service: 0x01, pid: 0x05, value: 96.0, offsetSec: 30),
            makeSample(9, service: 0x01, pid: 0x0C, value: 3600.0, offsetSec: 30),

            makeSample(10, service: 0x01, pid: 0x05, value: 96.0, offsetSec: 35),
            makeSample(11, service: 0x01, pid: 0x0C, value: 1800.0, offsetSec: 35),
            makeSample(12, service: 0x01, pid: 0x05, value: 95.0, offsetSec: 45),
            makeSample(13, service: 0x01, pid: 0x0C, value: 1800.0, offsetSec: 45),
            makeSample(14, service: 0x01, pid: 0x05, value: 93.0, offsetSec: 55),
            makeSample(15, service: 0x01, pid: 0x0C, value: 1800.0, offsetSec: 55)
        ]

        let recovery = policy.analyze(samples: samples).coolingRecovery
        XCTAssertEqual(recovery.recoveryEpisodeCount, 2)
        XCTAssertEqual(recovery.sampleCount, 6)
        XCTAssertEqual(try XCTUnwrap(recovery.averageCoolantDropRateCelsiusPerMinute), 7.5, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(recovery.maximumCoolantDropRateCelsiusPerMinute), 9.0, accuracy: 1e-9)
        XCTAssertNil(recovery.averageOilDropRateCelsiusPerMinute)
        XCTAssertNil(recovery.maximumOilDropRateCelsiusPerMinute)
    }

    /// 同刻・逆順を含む複数セッション横断集計の決定性と合算結果を検証します。
    ///
    /// 責務: 入力順序（逆順や同刻 `sessionID` 順）に依存せず同一の合算結果が得られることを確かめます。
    func testMultiSessionDeterminismAndAggregation() throws {
        let idA = ConnectionSessionID(rawValue: try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000001")))
        let idB = ConnectionSessionID(rawValue: try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000002")))
        let sameTime = baseDate.addingTimeInterval(1_000)

        let sessionA = ThermalManagementSessionInput(
            sessionID: idA,
            startedAt: sameTime,
            samples: [
                makeSample(0, service: 0x01, pid: 0x5C, value: 100.0, offsetSec: 1_000),
                makeSample(1, service: 0x01, pid: 0x5C, value: 118.0, offsetSec: 1_005)
            ]
        )
        let sessionB = ThermalManagementSessionInput(
            sessionID: idB,
            startedAt: sameTime,
            samples: [
                makeSample(0, service: 0x01, pid: 0x5C, value: 126.0, offsetSec: 1_000),
                makeSample(1, service: 0x01, pid: 0x5C, value: 127.0, offsetSec: 1_005)
            ]
        )
        let sessionEarlier = ThermalManagementSessionInput(
            sessionID: nil,
            startedAt: baseDate,
            samples: [
                makeSample(0, service: 0x01, pid: 0x5C, value: 50.0, offsetSec: 0),
                makeSample(1, service: 0x01, pid: 0x0C, value: 4_000.0, offsetSec: 0)
            ]
        )

        let forward = policy.analyze(sessions: [sessionEarlier, sessionA, sessionB])
        let reversed = policy.analyze(sessions: [sessionB, sessionA, sessionEarlier])
        XCTAssertEqual(forward, reversed)
        XCTAssertEqual(forward.analyzedSessionCount, 3)

        let oil = try XCTUnwrap(forward.oilThermalLoad)
        XCTAssertEqual(oil.sampleCount, 5)
        XCTAssertEqual(oil.normalDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(oil.warningDurationSeconds, 0.0, accuracy: 1e-9)
        XCTAssertEqual(oil.severeDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertEqual(oil.maximumOilTemperatureCelsius, 127.0)
        XCTAssertEqual(forward.coldRunStress.eventCount, 1)
    }

    /// 巡航時水温安定帯の全傾向区分と簡易 `analyze(samples:)` の自動開始時刻設定を検証します。
    ///
    /// 責務: 過冷却・安定・高温・変動拡大の各分類、および `startedAt == nil` 時に最古サンプル時刻が起点になることを確かめます。
    func testCruiseCoolantStabilityTendenciesAndAutoResolvedStartTime() throws {
        // 空入力 -> .insufficientData
        XCTAssertEqual(policy.analyze(sessions: []).cruiseCoolantStability.tendency, .insufficientData)

        // startedAt == nil で最古サンプル時刻 (offset=100s) を開始時刻とする自動設定確認:
        // offset=100s (水温60, 車速50) -> elapsed=0 -> 除外
        // offset=250s (水温65, 車速50) -> elapsed=150s < 300s かつ未暖気 -> 除外
        // offset=400s (水温72, 車速50) -> elapsed=300s >= 300s -> 採用 (平均 72 < 78 -> .overcoolingTendency)
        let autoStartSamples = [
            makeSample(0, service: 0x01, pid: 0x05, value: 60.0, offsetSec: 100),
            makeSample(1, service: 0x01, pid: 0x0D, value: 50.0, offsetSec: 100),
            makeSample(2, service: 0x01, pid: 0x05, value: 65.0, offsetSec: 250),
            makeSample(3, service: 0x01, pid: 0x0D, value: 50.0, offsetSec: 250),
            makeSample(4, service: 0x01, pid: 0x05, value: 72.0, offsetSec: 400),
            makeSample(5, service: 0x01, pid: 0x0D, value: 50.0, offsetSec: 400)
        ]
        let overcooling = policy.analyze(samples: autoStartSamples).cruiseCoolantStability
        XCTAssertEqual(overcooling.sampleCount, 1)
        XCTAssertEqual(overcooling.averageCoolantCelsius, 72.0)
        XCTAssertEqual(overcooling.tendency, .overcoolingTendency)

        // 安定帯 (88, 90, 89)
        let stable = policy.analyze(samples: [
            makeSample(0, service: 0x01, pid: 0x05, value: 88.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0D, value: 60.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x05, value: 90.0, offsetSec: 10),
            makeSample(3, service: 0x01, pid: 0x0D, value: 60.0, offsetSec: 10)
        ]).cruiseCoolantStability
        XCTAssertEqual(stable.tendency, .stableBand)

        // 高温傾向 (> 100°C)
        let elevated = policy.analyze(samples: [
            makeSample(0, service: 0x01, pid: 0x05, value: 104.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0D, value: 80.0, offsetSec: 0)
        ]).cruiseCoolantStability
        XCTAssertEqual(elevated.tendency, .elevatedTemperatureTendency)

        // 変動幅拡大 (78...100 内だが σ >= 5.0: [80, 96] -> avg=88, σ=11.31)
        let wide = policy.analyze(samples: [
            makeSample(0, service: 0x01, pid: 0x05, value: 80.0, offsetSec: 0),
            makeSample(1, service: 0x01, pid: 0x0D, value: 60.0, offsetSec: 0),
            makeSample(2, service: 0x01, pid: 0x05, value: 96.0, offsetSec: 10),
            makeSample(3, service: 0x01, pid: 0x0D, value: 60.0, offsetSec: 10)
        ]).cruiseCoolantStability
        XCTAssertEqual(wide.tendency, .wideFluctuation)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(wide.standardDeviationCoolantCelsius), 5.0)
    }

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: 指定した PID・数値・基準時刻オフセットから単一サンプルを構築します。
    private func makeSample(
        _ sequence: Int64,
        service: UInt8,
        pid: UInt16,
        value: Double,
        offsetSec: TimeInterval
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSec),
            request: OBDPIDRequest(service: service, pid: pid),
            value: value
        )
    }
}
