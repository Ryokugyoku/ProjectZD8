import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivetrainAnalysisPolicy` の 0.5 秒比判定・有段/CVT 解析・電スロ応答・AT 油温集計を検証します。
final class DrivetrainAnalysisPolicyTests: XCTestCase {
    private let policy = DrivetrainAnalysisPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 1_000_000)
    private let rpmPID = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private let speedPID = OBDPIDRequest(service: 0x01, pid: 0x0D)
    private let pedal49PID = OBDPIDRequest(service: 0x01, pid: 0x49)
    private let pedal5APID = OBDPIDRequest(service: 0x01, pid: 0x5A)
    private let throttle11PID = OBDPIDRequest(service: 0x01, pid: 0x11)
    private let throttle45PID = OBDPIDRequest(service: 0x01, pid: 0x45)
    private let atfPID = OBDPIDRequest(service: 0x21, pid: 0x17)

    /// 1 件のテレメトリ観測サンプルを生成します。
    ///
    /// 責務: 基準時刻からの経過秒と PID・値・定義範囲を指定したテスト入力を構築します。
    private func makeSample(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        isDecodable: Bool = true
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            request: request,
            value: value,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            isDecodable: isDecodable
        )
    }

    /// 指定ウィンドウ配列（回転数・車速）から 0.5 秒間隔のサンプル列を生成します。
    ///
    /// 責務: 1 ウィンドウあたり 1 組の RPM・車速ペアを時系列順に生成します。
    private func makeWindowSamples(
        pairs: [(rpm: Double, speed: Double)],
        startOffset: TimeInterval = 0.0,
        stepSeconds: TimeInterval = 0.5
    ) -> [SessionTelemetrySampleInput] {
        var samples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        for (idx, pair) in pairs.enumerated() {
            let t = startOffset + Double(idx) * stepSeconds
            samples.append(makeSample(sequence: seq, offsetSeconds: t, request: rpmPID, value: pair.rpm))
            seq += 1
            samples.append(makeSample(sequence: seq, offsetSeconds: t + 0.05, request: speedPID, value: pair.speed))
            seq += 1
        }
        return samples
    }

    /// 空入力・停止・極低速・非有限・範囲外サンプルが有効ウィンドウ 0 件として安全に処理されることを検証します。
    ///
    /// 責務: 無効観測値を除外し、有段/CVT・電スロ・AT 油温がすべて `nil` になることを確認します。
    func testEmptyAndInvalidSamplesReturnEmptyAnalysis() {
        let emptyResult = policy.analyze(sessions: [])
        XCTAssertEqual(emptyResult.requestedMode, .auto)
        XCTAssertEqual(emptyResult.effectiveTransmissionKind, .stepped)
        XCTAssertFalse(emptyResult.isClassificationConfident)
        XCTAssertEqual(emptyResult.sessionCount, 0)
        XCTAssertEqual(emptyResult.validDrivingWindowCount, 0)
        XCTAssertEqual(emptyResult.validDrivingDurationSeconds, 0, accuracy: 1e-9)
        XCTAssertNil(emptyResult.steppedResult)
        XCTAssertNil(emptyResult.cvtResult)
        XCTAssertNil(emptyResult.throttleResponse)
        XCTAssertNil(emptyResult.atfTemperature)
        XCTAssertEqual(emptyResult.classificationEvidence.sampleCount, 0)
        XCTAssertFalse(emptyResult.classificationEvidence.limitations.isEmpty)

        let invalidSamples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: rpmPID, value: 350),
            makeSample(sequence: 2, offsetSeconds: 0.1, request: speedPID, value: 20),
            makeSample(sequence: 3, offsetSeconds: 0.5, request: rpmPID, value: 1500),
            makeSample(sequence: 4, offsetSeconds: 0.6, request: speedPID, value: 4.5),
            makeSample(sequence: 5, offsetSeconds: 1.0, request: rpmPID, value: 1000),
            makeSample(sequence: 6, offsetSeconds: 1.1, request: speedPID, value: 150),
            makeSample(sequence: 7, offsetSeconds: 1.5, request: rpmPID, value: .nan),
            makeSample(sequence: 8, offsetSeconds: 1.6, request: speedPID, value: 40, isDecodable: false),
            makeSample(sequence: 9, offsetSeconds: 2.0, request: rpmPID, value: 9000, maximumValue: 8000),
            makeSample(sequence: 10, offsetSeconds: 2.1, request: speedPID, value: -1, minimumValue: 0)
        ]
        let filteredResult = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: invalidSamples)]
        )
        XCTAssertEqual(filteredResult.sessionCount, 1)
        XCTAssertEqual(filteredResult.validDrivingWindowCount, 0)
        XCTAssertNil(filteredResult.steppedResult)
        XCTAssertNil(filteredResult.cvtResult)
    }

    /// `.auto` モードで有効ウィンドウ数が 20 件未満（10 秒未満）の場合に暫定有段判定になることを検証します。
    ///
    /// 責務: 最小サンプル数未満での `isClassificationConfident == false` と限界事項記載を確認します。
    func testAutoModeWithUnderTwentyWindowsMarksProvisionalStepped() {
        let pairs = Array(repeating: (rpm: 2000.0, speed: 40.0), count: 10)
        let session = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: pairs))
        let result = policy.analyze(sessions: [session])

        XCTAssertEqual(result.effectiveTransmissionKind, .stepped)
        XCTAssertFalse(result.isClassificationConfident)
        XCTAssertEqual(result.validDrivingWindowCount, 10)
        XCTAssertEqual(result.validDrivingDurationSeconds, 5.0, accuracy: 1e-9)
        XCTAssertNotNil(result.steppedResult)
        XCTAssertNil(result.cvtResult)
        XCTAssertTrue(result.classificationEvidence.limitations.contains { $0.contains("10 件") })
    }

    /// `.auto` モードで離散したギア段クラスタ分布から有段ミッションと自動判定されることを検証します。
    ///
    /// 責務: 複数ピーク集中率と谷深さ基準を満たす場合に `.stepped` かつ高信頼判定となることを確認します。
    func testAutoModeDetectsSteppedDiscreteClusters() {
        let gear1 = Array(repeating: (rpm: 3000.0, speed: 24.0), count: 12) // ratio 8
        let gear2 = Array(repeating: (rpm: 2500.0, speed: 45.0), count: 12) // ratio 18
        let gear3 = Array(repeating: (rpm: 2000.0, speed: 70.0), count: 12) // ratio 35
        let session = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: makeWindowSamples(pairs: gear1 + gear2 + gear3)
        )
        let result = policy.analyze(sessions: [session])

        XCTAssertEqual(result.requestedMode, .auto)
        XCTAssertEqual(result.effectiveTransmissionKind, .stepped)
        XCTAssertTrue(result.isClassificationConfident)
        XCTAssertNotNil(result.steppedResult)
        XCTAssertNil(result.cvtResult)
        XCTAssertEqual(result.classificationEvidence.title, "analysis.drivetrain.classification.evidence.title")
        XCTAssertEqual(result.classificationEvidence.usedPIDs.map(\.hexCode), ["01/0C", "01/0D"])
    }

    /// `.auto` モードで連続分布および狭帯域フォールバック時に適切に CVT/有段判定されることを検証します。
    ///
    /// 責務: 連続的な比変化で `.cvt` 高信頼判定となり、単一狭帯域では設定ギア有無で分岐することを確認します。
    func testAutoModeDetectsCVTContinuousDistributionAndNarrowFallback() {
        let continuousPairs: [(rpm: Double, speed: Double)] = (0..<30).map { (rpm: 2000.0, speed: 20.0 + Double($0) * 2.0) }
        let cvtResult = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: continuousPairs))])
        XCTAssertEqual(cvtResult.effectiveTransmissionKind, .cvt)
        XCTAssertTrue(cvtResult.isClassificationConfident)
        XCTAssertNotNil(cvtResult.cvtResult)
        XCTAssertNil(cvtResult.steppedResult)

        let narrowPairs = Array(repeating: (rpm: 2000.0, speed: 50.0), count: 24)
        let narrowSession = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: narrowPairs))
        let noGears = policy.analyze(sessions: [narrowSession], profile: TransmissionAnalysisProfile(mode: .auto))
        XCTAssertEqual(noGears.effectiveTransmissionKind, .cvt)
        XCTAssertFalse(noGears.isClassificationConfident)

        let withGears = policy.analyze(sessions: [narrowSession], profile: TransmissionAnalysisProfile(mode: .auto, gearRatios: [3.6, 2.1, 1.4]))
        XCTAssertEqual(withGears.effectiveTransmissionKind, .stepped)
        XCTAssertFalse(withGears.isClassificationConfident)
    }

    /// 独立ピークが 2 個以上ありつつも谷浅または集中率不足で `.cvt` 高信頼判定になる境界を検証します。
    ///
    /// 責務: 2 ピーク検出後も `valley / lowerPeak >= 0.55` または `concentration < 0.55` で CVT へ分類されることを確認します。
    func testAutoModeTwoPeaksWithShallowValleyOrLowConcentrationClassifyAsCVT() {
        // 1. 2 ピークあり・集中率 >= 0.55 だが谷浅 (valley/lowerPeak = 0.714 >= 0.55)
        let shallowRatios = Array(repeating: 14.9, count: 6) + Array(repeating: 15.5, count: 3)
            + Array(repeating: 16.2, count: 3) + Array(repeating: 16.8, count: 3) + Array(repeating: 17.5, count: 6)
        let shallowPairs: [(rpm: Double, speed: Double)] = shallowRatios.map { (rpm: 2000.0, speed: $0 * 2.0) }
        let shallowRes = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: shallowPairs))]
        )
        XCTAssertEqual(shallowRes.effectiveTransmissionKind, .cvt)
        XCTAssertTrue(shallowRes.isClassificationConfident)
        XCTAssertNotNil(shallowRes.cvtResult)

        // 2. 2 ピークあり・谷ありだが広域分散により集中率不足 (8/24 = 0.333 < 0.55)
        let lowConcRamp: [Double] = (0..<16).map { 12.0 + Double($0) * 1.2 }
        let lowConcRatios: [Double] = Array(repeating: 10.0, count: 4) + Array(repeating: 35.0, count: 4) + lowConcRamp
        let lowConcPairs: [(rpm: Double, speed: Double)] = lowConcRatios.map { (rpm: 2000.0, speed: $0 * 2.0) }
        let lowConcRes = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: lowConcPairs))]
        )
        XCTAssertEqual(lowConcRes.effectiveTransmissionKind, .cvt)
        XCTAssertTrue(lowConcRes.isClassificationConfident)
        XCTAssertNotNil(lowConcRes.cvtResult)
    }

    /// 手動指定モード（`.stepped` / `.cvt`）の尊重とプロファイル Codable 復元を検証します。
    ///
    /// 責務: 分布に関わらず手動選択が優先適用されること、およびプロファイル欠損キー復号を確認します。
    func testManualModesOverrideDistributionAndProfileCodable() throws {
        let continuousPairs: [(rpm: Double, speed: Double)] = (0..<30).map { (rpm: 2000.0, speed: 20.0 + Double($0) * 2.0) }
        let continuousSession = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: continuousPairs))
        let forcedStepped = policy.analyze(sessions: [continuousSession], profile: TransmissionAnalysisProfile(mode: .stepped))
        XCTAssertEqual(forcedStepped.requestedMode, .stepped)
        XCTAssertEqual(forcedStepped.effectiveTransmissionKind, .stepped)
        XCTAssertTrue(forcedStepped.isClassificationConfident)
        XCTAssertNotNil(forcedStepped.steppedResult)

        let discretePairs = Array(repeating: (rpm: 3000.0, speed: 24.0), count: 12) + Array(repeating: (rpm: 2000.0, speed: 70.0), count: 12)
        let forcedCVT = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: discretePairs))],
            profile: TransmissionAnalysisProfile(mode: .cvt)
        )
        XCTAssertEqual(forcedCVT.effectiveTransmissionKind, .cvt)
        XCTAssertTrue(forcedCVT.isClassificationConfident)
        XCTAssertNotNil(forcedCVT.cvtResult)
        XCTAssertEqual(TransmissionKindSelection.cvt.localizationKey, "analysis.drivetrain.transmission_mode.cvt")

        let decoded = try JSONDecoder().decode(TransmissionAnalysisProfile.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.mode, .auto)
        XCTAssertEqual(decoded.gearRatios, [])
    }

    /// 理論ギア比と駆動諸元設定時のギア滞在集計・確定シフト回数・算出根拠を検証します。
    ///
    /// 責務: 各ギア段の滞在時間・比率・RPM 統計と連続 2 ウィンドウ以上の確定シフト計数を確認します。
    func testSteppedConfiguredGearRatiosAndConfirmedShiftCounting() {
        // 換算式: speed = (rpm * 60 * 2.0) / (1000 * 4.0 * gearRatio) = 0.03 * rpm / gearRatio
        // 1速 (ratio 3.0) @ 3000rpm -> 30.0 km/h, 2速 (ratio 2.0) @ 3000rpm -> 45.0 km/h, 3速 (ratio 1.0) @ 2000rpm -> 60.0 km/h
        let profile = TransmissionAnalysisProfile(
            mode: .stepped,
            finalDriveRatio: 4.0,
            gearRatios: [3.0, 2.0, 1.0],
            tireCircumferenceMeters: 2.0,
            presetCode: "ZD8-MT"
        )
        let g1 = [(rpm: 2800.0, speed: 28.0), (rpm: 3200.0, speed: 32.0), (rpm: 3000.0, speed: 30.0)] // 3 windows G1
        let noiseG2 = [(rpm: 3000.0, speed: 45.0)] // 1 window noise -> not confirmed shift
        let backG1 = [(rpm: 3000.0, speed: 30.0)]
        let g2 = Array(repeating: (rpm: 3000.0, speed: 45.0), count: 4) // shift +1 (G1 -> G2)
        let g3 = Array(repeating: (rpm: 2000.0, speed: 60.0), count: 4) // shift +1 (G2 -> G3)
        let session = DrivetrainAnalysisSessionInput(
            startedAt: baseDate,
            samples: makeWindowSamples(pairs: g1 + noiseG2 + backG1 + g2 + g3)
        )
        let result = policy.analyze(sessions: [session], profile: profile)
        guard let stepped = result.steppedResult else { return XCTFail("Expected steppedResult") }
        XCTAssertEqual(stepped.ratioSource, .configuredGearRatios)
        XCTAssertEqual(stepped.totalShiftCount, 2)
        XCTAssertEqual(stepped.shiftsPerMinute ?? 0, 2.0 / (6.5 / 60.0), accuracy: 1e-6)
        XCTAssertEqual(stepped.gearSummaries.map(\.gearNumber), [1, 2, 3])
        XCTAssertEqual(stepped.gearSummaries[0].windowCount, 4)
        XCTAssertEqual(stepped.gearSummaries[0].durationSeconds, 2.0, accuracy: 1e-9)
        XCTAssertEqual(stepped.gearSummaries[0].usageRatio, 4.0 / 13.0, accuracy: 1e-9)
        XCTAssertEqual(stepped.gearSummaries[0].averageRPM, 3000.0, accuracy: 1e-9)
        XCTAssertEqual(stepped.gearSummaries[0].minimumRPM, 2800.0, accuracy: 1e-9)
        XCTAssertEqual(stepped.gearSummaries[0].maximumRPM, 3200.0, accuracy: 1e-9)
        XCTAssertTrue(stepped.gearSummaries[0].isConfiguredGearRatio)
        XCTAssertEqual(stepped.gearSummaries[1].windowCount, 5) // 1 noise + 4 confirmed
        XCTAssertTrue(stepped.evidence.formulaExpression.contains("gear_ratio"))
    }

    /// ギア比配列空・諸元不足時の自動クラスタ順位フォールバックを検証します。
    ///
    /// 責務: `ratioSource == .clusteredPeaks` へのフォールバックと制限事項メッセージ出力を確認します。
    func testSteppedEmptyOrIncompleteProfileFallsBackToClusteredPeaks() {
        let g1 = Array(repeating: (rpm: 3000.0, speed: 24.0), count: 12)
        let g2 = Array(repeating: (rpm: 2000.0, speed: 70.0), count: 12)
        let session = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: g1 + g2))

        let emptyGears = policy.analyze(sessions: [session], profile: TransmissionAnalysisProfile(mode: .stepped))
        XCTAssertEqual(emptyGears.steppedResult?.ratioSource, .clusteredPeaks)
        XCTAssertEqual(emptyGears.steppedResult?.gearSummaries.count, 2)
        XCTAssertFalse(emptyGears.steppedResult?.gearSummaries.first?.isConfiguredGearRatio ?? true)
        XCTAssertTrue(emptyGears.steppedResult?.evidence.limitations.contains { $0.contains("ギア比配列が未設定") } ?? false)

        let missingGeometry = policy.analyze(
            sessions: [session],
            profile: TransmissionAnalysisProfile(mode: .stepped, finalDriveRatio: 4.1, gearRatios: [3.6, 2.1])
        )
        XCTAssertEqual(missingGeometry.steppedResult?.ratioSource, .clusteredPeaks)
        XCTAssertTrue(missingGeometry.steppedResult?.evidence.limitations.contains { $0.contains("タイヤ外周長が未設定") } ?? false)
    }

    /// CVT モードの連続レシオ範囲・単位種別・レシオ張り付き比率を検証します。
    ///
    /// 責務: 20 ウィンドウ（10 秒）以上の一定比滞留で張り付き比率が計上され、諸元有無で単位が切り替わることを確認します。
    func testCVTRatioRangeStickingAndUnitKind() {
        // 22 windows at constant ratio (40 km/h @ 2000 rpm -> 20.0) + 8 windows varied
        let stuck = Array(repeating: (rpm: 2000.0, speed: 40.0), count: 22)
        let varied: [(rpm: Double, speed: Double)] = (0..<8).map { (rpm: 2000.0, speed: 50.0 + Double($0) * 5.0) } // 25..42.5
        let session = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: stuck + varied))

        let withoutGeometry = policy.analyze(sessions: [session], profile: TransmissionAnalysisProfile(mode: .cvt))
        guard let cvt = withoutGeometry.cvtResult else { return XCTFail("Expected cvtResult") }
        XCTAssertEqual(cvt.ratioUnitKind, .speedPer1000RPM)
        XCTAssertEqual(cvt.minimumRatio, 20.0, accuracy: 1e-9)
        XCTAssertEqual(cvt.maximumRatio, 42.5, accuracy: 1e-9)
        XCTAssertEqual(cvt.medianRatio, 20.0, accuracy: 1e-9)
        XCTAssertEqual(cvt.ratioStickingDurationSeconds, 11.0, accuracy: 1e-9)
        XCTAssertEqual(cvt.ratioStickingRatio, 22.0 / 30.0, accuracy: 1e-9)

        let withGeometry = policy.analyze(
            sessions: [session],
            profile: TransmissionAnalysisProfile(mode: .cvt, finalDriveRatio: 3.9, tireCircumferenceMeters: 2.0)
        )
        XCTAssertEqual(withGeometry.cvtResult?.ratioUnitKind, .effectiveTransmissionRatio)
        XCTAssertTrue(withGeometry.cvtResult?.evidence.formulaExpression.contains("total_ratio") ?? false)
    }

    /// CVT 巡航回転数ドリフト（複数セッション比較・セッション内傾き）と同刻タイブレーク決定性を検証します。
    ///
    /// 責務: 前回比較差分・前後半差・rpm/h 傾きと、同刻 `startedAt` セッション入力順非依存性を確認します。
    func testCVTCruiseRPMDriftAndSameTimestampTieBreakDeterminism() {
        let idA = ConnectionSessionID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!)
        let idB = ConnectionSessionID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!)

        // セッションA（先行タイブレーク）: 60 km/h 帯で 1800 rpm 定速
        let pairsA = Array(repeating: (rpm: 1800.0, speed: 60.0), count: 8)
        let sessionA = DrivetrainAnalysisSessionInput(sessionID: idA, startedAt: baseDate, samples: makeWindowSamples(pairs: pairsA))

        // セッションB（後続タイブレーク）: 60 km/h 帯で 2000 -> 2230 rpm へ上昇（計 12 秒 >= 10 秒）
        let densePairsB: [(rpm: Double, speed: Double)] = (0..<24).map { (rpm: 2000.0 + Double($0) * 10.0, speed: 60.0) }
        let sessionB = DrivetrainAnalysisSessionInput(
            sessionID: idB,
            startedAt: baseDate,
            samples: makeWindowSamples(pairs: densePairsB)
        )

        let profile = TransmissionAnalysisProfile(mode: .cvt)
        let resAB = policy.analyze(sessions: [sessionA, sessionB], profile: profile)
        let resBA = policy.analyze(sessions: [sessionB, sessionA], profile: profile)

        XCTAssertEqual(resAB, resBA)
        guard let drift = resAB.cvtResult?.cruiseRPMDrift else { return XCTFail("Expected cruiseRPMDrift") }
        XCTAssertEqual(drift.speedBandLowerKmh, 60.0, accuracy: 1e-9)
        XCTAssertEqual(drift.speedBandUpperKmh, 70.0, accuracy: 1e-9)
        XCTAssertEqual(drift.previousMedianRPM ?? 0, 1800.0, accuracy: 1e-9)
        XCTAssertEqual(drift.previousComparisonDeltaRPM ?? -1, 320.0, accuracy: 1e-6)
        XCTAssertEqual(drift.intraSessionDeltaRPM ?? -1, 115.0, accuracy: 1e-6)
        XCTAssertEqual(drift.intraSessionSlopeRPMPerHour ?? -1, 72_000.0, accuracy: 1e-3)

        // 複数 10 km/h 帯がある場合の代表速度帯選択 (50 km/h 帯 7 件 vs 70 km/h 帯 11 件 -> 70..<80 が選出)
        let band50 = Array(repeating: (rpm: 1700.0, speed: 52.0), count: 8)
        let accelGap = [(rpm: 2500.0, speed: 62.0)]
        let band70 = Array(repeating: (rpm: 2100.0, speed: 74.0), count: 12)
        let multiBandRes = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: band50 + accelGap + band70))],
            profile: profile
        )
        XCTAssertEqual(multiBandRes.cvtResult?.cruiseRPMDrift?.speedBandLowerKmh ?? -1, 70.0, accuracy: 1e-9)
        XCTAssertEqual(multiBandRes.cvtResult?.cruiseRPMDrift?.speedBandUpperKmh ?? -1, 80.0, accuracy: 1e-9)
    }

    /// 定速巡航サンプルが 6 件未満の CVT セッションで巡航ドリフトが `nil` になることを検証します。
    ///
    /// 責務: 巡航区間不足時の `cruiseRPMDrift == nil` と限界事項追記を確認します。
    func testCVTInsufficientCruiseSamplesOmitsCruiseDrift() {
        let pairs: [(rpm: Double, speed: Double)] = (0..<22).map { idx in
            let index = Double(idx)
            return (rpm: 2000.0 + index * 50.0, speed: 15.0 + index * 3.0) // 速度差 3 km/h > 2 km/h
        }
        let session = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: makeWindowSamples(pairs: pairs))
        let result = policy.analyze(sessions: [session], profile: TransmissionAnalysisProfile(mode: .cvt))

        XCTAssertNil(result.cvtResult?.cruiseRPMDrift)
        XCTAssertTrue(result.cvtResult?.evidence.limitations.contains { $0.contains("定速巡航ウィンドウが 6 件未満") } ?? false)
    }

    /// 電スロ追従応答の PID 優先フォールバック・追従比中央値・踏み込み追従遅延を検証します。
    ///
    /// 責務: 代替 PID 選択、0.5 秒以内の最近傍ペアリング、+5% 踏み込みステップ遅延計測を確認します。
    func testElectronicThrottlePriorityRatioAndStepLag() {
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal5APID, value: 10.0),
            makeSample(sequence: 2, offsetSeconds: 0.0, request: throttle45PID, value: 8.0),
            // +20% 踏み込みステップ (0.5s <= 1.0s)
            makeSample(sequence: 3, offsetSeconds: 0.5, request: pedal5APID, value: 30.0),
            makeSample(sequence: 4, offsetSeconds: 0.5, request: throttle45PID, value: 9.0),  // +1% (未反応)
            makeSample(sequence: 5, offsetSeconds: 0.7, request: throttle45PID, value: 24.0), // lag = 0.2s (+16% >= +2%)
            makeSample(sequence: 6, offsetSeconds: 2.5, request: pedal5APID, value: 40.0),
            makeSample(sequence: 7, offsetSeconds: 2.6, request: throttle45PID, value: 32.0)
        ]
        let result = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: samples)])
        guard let throttle = result.throttleResponse else { return XCTFail("Expected throttleResponse") }
        XCTAssertEqual(throttle.sampleCount, 3)
        XCTAssertEqual(throttle.stepEventCount, 1)
        XCTAssertEqual(throttle.averageResponseLagSeconds ?? -1, 0.2, accuracy: 1e-6)
        XCTAssertEqual(throttle.medianThrottleToPedalRatio, 0.8, accuracy: 1e-6) // ratios: 0.8, 0.3, 0.8 -> median 0.8
        XCTAssertEqual(throttle.peakPedalPercent, 40.0, accuracy: 1e-9)
        XCTAssertEqual(throttle.peakThrottlePercent, 32.0, accuracy: 1e-9)
        XCTAssertEqual(throttle.evidence.usedPIDs.map(\.hexCode), ["01/5A", "01/45"])
    }

    /// ペダル/スロットル未取得または有効ペア不在時に電スロ応答が `nil` になることを検証します。
    ///
    /// 責務: スロットルのみ・ペダル開度 < 5% のみ・ステップなし時の各境界挙動を確認します。
    func testElectronicThrottleMissingOrStepAbsentBehavior() {
        let onlyPedal = [makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal49PID, value: 25.0)]
        let missingThrottle = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: onlyPedal)])
        XCTAssertNil(missingThrottle.throttleResponse)

        let lowPedal = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal49PID, value: 3.0),
            makeSample(sequence: 2, offsetSeconds: 0.1, request: throttle11PID, value: 2.0)
        ]
        let belowThreshold = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: lowPedal)])
        XCTAssertNil(belowThreshold.throttleResponse)

        let steadySamples = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal49PID, value: 20.0),
            makeSample(sequence: 2, offsetSeconds: 0.1, request: throttle11PID, value: 15.0),
            makeSample(sequence: 3, offsetSeconds: 1.0, request: pedal49PID, value: 21.0),
            makeSample(sequence: 4, offsetSeconds: 1.1, request: throttle11PID, value: 16.0)
        ]
        let steadyResult = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: steadySamples)])
        XCTAssertNotNil(steadyResult.throttleResponse)
        XCTAssertNil(steadyResult.throttleResponse?.averageResponseLagSeconds)
        XCTAssertEqual(steadyResult.throttleResponse?.stepEventCount, 0)
        XCTAssertTrue(steadyResult.throttleResponse?.evidence.limitations.contains { $0.contains("踏み込みイベントが検出されない") } ?? false)

        // 踏込みはあるが +2.0% 未達 (+1.5%) および 2.1 秒遅延反応（2.0s タイムアウト超過）
        let timeoutSamples = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal49PID, value: 10.0),
            makeSample(sequence: 2, offsetSeconds: 0.0, request: throttle11PID, value: 10.0),
            makeSample(sequence: 3, offsetSeconds: 0.5, request: pedal49PID, value: 30.0),
            makeSample(sequence: 4, offsetSeconds: 0.5, request: throttle11PID, value: 11.5), // +1.5% < +2.0%
            makeSample(sequence: 5, offsetSeconds: 2.6, request: throttle11PID, value: 25.0)  // 2.1s > 2.0s timeout
        ]
        let timeoutRes = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: timeoutSamples)])
        XCTAssertNotNil(timeoutRes.throttleResponse)
        XCTAssertEqual(timeoutRes.throttleResponse?.stepEventCount, 0)
        XCTAssertNil(timeoutRes.throttleResponse?.averageResponseLagSeconds)

        // 踏込み前ベースライン不在 (pedal ステップ時刻 t=0.5 以前 1.0s 以内に throttle なし)
        let noBaselineSamples = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal49PID, value: 10.0),
            makeSample(sequence: 2, offsetSeconds: 0.5, request: pedal49PID, value: 30.0),
            makeSample(sequence: 3, offsetSeconds: 0.8, request: throttle11PID, value: 25.0)
        ]
        let noBaselineRes = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: noBaselineSamples)])
        XCTAssertEqual(noBaselineRes.throttleResponse?.stepEventCount, 0)
        XCTAssertNil(noBaselineRes.throttleResponse?.averageResponseLagSeconds)
    }

    /// AT 油温（`0x21/0x17`）の最大・平均・高温度帯積分および単一サンプルフォールバックを検証します。
    ///
    /// 責務: 適応途絶上限 5.0 秒超の 0 秒除外・跨ぎ区間 0.5 倍積分・カスタムしきい値・不在時 `nil` を確認します。
    func testATFTemperatureIntegrationAndMissingFallback() {
        XCTAssertNil(policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: [])]).atfTemperature)

        let singleSample = [makeSample(sequence: 1, offsetSeconds: 0.0, request: atfPID, value: 115.0)]
        let single = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: singleSample)],
            atfHighTemperatureThresholdCelsius: .nan
        )
        XCTAssertEqual(single.atfTemperature?.highTemperatureThresholdCelsius ?? 0, 110.0, accuracy: 1e-9)
        XCTAssertEqual(single.atfTemperature?.highTemperatureRatio ?? 0, 1.0, accuracy: 1e-9)

        let multiSamples = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: atfPID, value: 100.0),
            makeSample(sequence: 2, offsetSeconds: 2.0, request: atfPID, value: 112.0),
            makeSample(sequence: 3, offsetSeconds: 4.0, request: atfPID, value: 116.0),
            makeSample(sequence: 4, offsetSeconds: 14.0, request: atfPID, value: 96.0)
        ]
        let multi = policy.analyze(
            sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: multiSamples)],
            atfHighTemperatureThresholdCelsius: 110.0
        )
        guard let atf = multi.atfTemperature else { return XCTFail("Expected atfTemperature") }
        XCTAssertEqual(atf.minimumTemperatureCelsius, 96.0, accuracy: 1e-9)
        XCTAssertEqual(atf.maxTemperatureCelsius, 116.0, accuracy: 1e-9)
        XCTAssertEqual(atf.averageTemperatureCelsius, 106.0, accuracy: 1e-9)
        XCTAssertEqual(atf.highTemperatureDurationSeconds, 3.0, accuracy: 1e-9)
        XCTAssertEqual(atf.highTemperatureRatio, 3.0 / 4.0, accuracy: 1e-9)
        XCTAssertEqual(atf.sampleCount, 4)
        XCTAssertEqual(atf.evidence.usedPIDs.map(\.hexCode), ["21/17"])
        XCTAssertTrue(atf.evidence.limitations.contains { $0.contains("約 2.0 秒") })
    }

    /// CVT 張り付き途切れ・ギャップ上限超過と電スロ 1.5 秒クールダウン制御を検証します。
    ///
    /// 責務: レシオ張り付きが 20 ウィンドウ未満や通信途絶ギャップで計上されないこと、連続踏み込みが間引かれることを確認します。
    func testCVTStickingGapResetAndThrottleCooldown() {
        let part1 = makeWindowSamples(pairs: Array(repeating: (rpm: 2000.0, speed: 40.0), count: 12), startOffset: 0.0)
        let part2 = makeWindowSamples(pairs: Array(repeating: (rpm: 2000.0, speed: 40.0), count: 12), startOffset: 10.0)
        let cvtSession = DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: part1 + part2)
        let cvtRes = policy.analyze(sessions: [cvtSession], profile: TransmissionAnalysisProfile(mode: .cvt))
        XCTAssertEqual(cvtRes.cvtResult?.ratioStickingDurationSeconds ?? -1, 0.0, accuracy: 1e-9)

        let throttleSamples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: pedal49PID, value: 10.0),
            makeSample(sequence: 2, offsetSeconds: 0.0, request: throttle11PID, value: 8.0),
            makeSample(sequence: 3, offsetSeconds: 0.5, request: pedal49PID, value: 25.0),
            makeSample(sequence: 4, offsetSeconds: 0.8, request: throttle11PID, value: 20.0), // lag 0.3s
            makeSample(sequence: 5, offsetSeconds: 1.2, request: pedal49PID, value: 40.0),   // 0.7s < 1.5s クールダウン内
            makeSample(sequence: 6, offsetSeconds: 1.4, request: throttle11PID, value: 35.0)
        ]
        let throttleRes = policy.analyze(sessions: [DrivetrainAnalysisSessionInput(startedAt: baseDate, samples: throttleSamples)])
        XCTAssertEqual(throttleRes.throttleResponse?.stepEventCount, 1)
        XCTAssertEqual(throttleRes.throttleResponse?.averageResponseLagSeconds ?? -1, 0.3, accuracy: 1e-6)
    }
}
