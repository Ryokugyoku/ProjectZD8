import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivingChassisDynamicsPolicy` および `DrivingChassisDynamicsResult` を検証します。
final class DrivingChassisDynamicsPolicyTests: XCTestCase {
    private let policy = DrivingChassisDynamicsPolicy()
    private let safetyValidator = SessionAnalysisSafetyValidator()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 5_000_000)

    private let steerReq = OBDPIDRequest(service: 0x22, pid: 0x1021, header: 0x7B0)
    private let brakeSwReq = OBDPIDRequest(service: 0x22, pid: 0x1022, header: 0x7B0)
    private let brakePressReq = OBDPIDRequest(service: 0x22, pid: 0x1023, header: 0x7B0)
    private let latGReq = OBDPIDRequest(service: 0x22, pid: 0x1024, header: 0x7B0)
    private let longGReq = OBDPIDRequest(service: 0x22, pid: 0x1025, header: 0x7B0)
    private let yawReq = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
    private let flReq = OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7B0)
    private let frReq = OBDPIDRequest(service: 0x22, pid: 0x1031, header: 0x7B0)
    private let rlReq = OBDPIDRequest(service: 0x22, pid: 0x1032, header: 0x7B0)
    private let rrReq = OBDPIDRequest(service: 0x22, pid: 0x1033, header: 0x7B0)

    /// 安定した UUID から `ConnectionSessionID` を生成します。
    ///
    /// 責務: セッションソート順の決定性テストで使う再現可能な識別子を作成します。
    private func makeSessionID(_ suffix: Int) -> ConnectionSessionID {
        let formatted = String(format: "00000000-0000-0000-0000-%012d", suffix)
        return ConnectionSessionID(rawValue: UUID(uuidString: formatted)!)
    }

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: オフセット時刻・値・単位・由来フラグを指定した観測サンプルを構築します。
    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        canonicalKey: String?,
        unit: String? = nil,
        nameKey: String? = nil,
        minVal: Double? = nil,
        maxVal: Double? = nil,
        status: OBDPIDVerificationStatus = .verified,
        origin: OBDPIDOriginKind = .officialAdmin,
        isDecodable: Bool = true
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            request: request,
            nameKey: nameKey,
            value: value,
            unit: unit,
            minimumValue: minVal,
            maximumValue: maxVal,
            canonicalMetricKey: canonicalKey,
            verificationStatus: status,
            isDecodable: isDecodable,
            originKind: origin
        )
    }

    /// テスト用の `OBDPIDDefinition` を生成します。
    ///
    /// 責務: 検証状態・廃止フラグ・値域・リビジョンを備えた定義を構築します。
    private func makeDefinition(
        request: OBDPIDRequest,
        canonicalKey: String? = nil,
        nameKey: String = "obd.pid.chassis.test",
        unit: String = "",
        minVal: Double? = nil,
        maxVal: Double? = nil,
        status: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        origin: OBDPIDOriginKind = .officialAdmin,
        masterSource: OBDPIDMasterSource = .bundled,
        revision: Int = 2
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service,
            pid: request.pid,
            header: request.header,
            canonicalMetricKey: canonicalKey,
            nameKey: nameKey,
            requiredByteCount: 2,
            formula: "A",
            unit: unit,
            minimumValue: minVal,
            maximumValue: maxVal,
            verificationStatus: status,
            isDeprecated: isDeprecated,
            masterSource: masterSource,
            sourceURI: "https://example.invalid/pid",
            revision: revision,
            originKind: origin
        )
    }

    /// 空入力時の `nil` 返却と結果型初期化クランプを検証します。
    ///
    /// 責務: サンプル 0 件時に 0 埋めせず全指標が `nil` になること、および負値クランプを確認します。
    func testEmptyInputsAndResultClampingReturnNilSummaries() {
        let emptySamples = policy.analyze(samples: [])
        XCTAssertEqual(emptySamples.analyzedSessionCount, 1)
        XCTAssertNil(emptySamples.steeringAngle)
        XCTAssertNil(emptySamples.brakeSwitch)
        XCTAssertNil(emptySamples.brakePressure)
        XCTAssertNil(emptySamples.wheelSpeeds)
        XCTAssertNil(emptySamples.lateralAcceleration)
        XCTAssertNil(emptySamples.longitudinalAcceleration)
        XCTAssertNil(emptySamples.yawRate)

        let emptySessions = policy.analyze(sessions: [])
        XCTAssertEqual(emptySessions.analyzedSessionCount, 0)
        XCTAssertNil(emptySessions.steeringAngle)
        XCTAssertNil(emptySessions.wheelSpeeds)

        let dummyEvidence = CalculationEvidenceDescriptor(
            title: "t", usedPIDs: [], usedWeatherMetrics: [], extractionConditions: [],
            formulaExpression: "f", referenceThresholds: [], sampleCount: 0, limitations: []
        )
        let clampedMetric = DrivingChassisDynamicsResult.MetricSummary(
            unit: "°", sampleCount: -4, minValue: 0, medianValue: 0, p95Value: 0,
            maxValue: 0, latestValue: nil, evidence: dummyEvidence
        )
        XCTAssertEqual(clampedMetric.sampleCount, 0)
        let clampedSteer = DrivingChassisDynamicsResult.SteeringSummary(
            statistics: clampedMetric, maxLeftAngleDegrees: nil,
            maxRightAngleDegrees: nil, maxAbsoluteAngleDegrees: -12
        )
        XCTAssertEqual(clampedSteer.maxAbsoluteAngleDegrees, 0)
        let clampedBrake = DrivingChassisDynamicsResult.BrakeSwitchSummary(
            sampleCount: -1, onSampleCount: -2, onEventCount: -3, onSampleRatio: 1.5,
            onTotalSeconds: -1, totalObservedSeconds: -5, medianGapSeconds: nil, evidence: dummyEvidence
        )
        XCTAssertEqual(clampedBrake.sampleCount, 0)
        XCTAssertEqual(clampedBrake.onSampleCount, 0)
        XCTAssertEqual(clampedBrake.onEventCount, 0)
        XCTAssertEqual(clampedBrake.onSampleRatio, 1.0, accuracy: 1e-9)
        XCTAssertEqual(clampedBrake.onTotalSeconds, 0)
        XCTAssertEqual(clampedBrake.totalObservedSeconds, 0)
        let clampedResult = DrivingChassisDynamicsResult(
            analyzedSessionCount: -9, steeringAngle: nil, brakeSwitch: nil, brakePressure: nil,
            wheelSpeeds: nil, lateralAcceleration: nil, longitudinalAcceleration: nil, yawRate: nil
        )
        XCTAssertEqual(clampedResult.analyzedSessionCount, 0)
    }

    /// 操舵角（左右最大舵角）・ブレーキ油圧・横/前後G・ヨーレート・安全表現を検証します。
    ///
    /// 責務: 連続値統計・左右別舵角上限・片側操舵時の `nil`・単位フォールバック・禁止語非混入を確認します。
    func testSteeringAngleBrakePressureLateralLongitudinalGAndYawRate() throws {
        let defs: [OBDPIDRequest: OBDPIDDefinition] = [
            brakePressReq: makeDefinition(
                request: brakePressReq, canonicalKey: "brake_pressure", nameKey: "def.brake.press",
                unit: "kPa", masterSource: .cloudkitPublic, revision: 4
            )
        ]
        let samples = [
            makeSample(seq: 1, offset: 0, request: steerReq, value: -120.0, canonicalKey: "steering_angle", unit: "°"),
            makeSample(seq: 2, offset: 1, request: steerReq, value: 0.0, canonicalKey: "steering_angle", unit: "°"),
            makeSample(seq: 3, offset: 2, request: steerReq, value: 95.0, canonicalKey: "steering_angle", unit: "°"),
            makeSample(seq: 4, offset: 0, request: brakePressReq, value: 1200.0, canonicalKey: nil, unit: "  "),
            makeSample(seq: 5, offset: 2, request: brakePressReq, value: 4800.0, canonicalKey: nil),
            makeSample(seq: 6, offset: 0, request: latGReq, value: -0.65, canonicalKey: "lateral_acceleration"),
            makeSample(seq: 7, offset: 1, request: latGReq, value: 0.85, canonicalKey: "lateral_acceleration"),
            makeSample(seq: 8, offset: 0, request: longGReq, value: -0.92, canonicalKey: "longitudinal_acceleration"),
            makeSample(seq: 9, offset: 1, request: longGReq, value: 0.45, canonicalKey: "longitudinal_acceleration"),
            makeSample(seq: 10, offset: 0, request: yawReq, value: -18.5, canonicalKey: "yaw_rate"),
            makeSample(seq: 11, offset: 1, request: yawReq, value: 24.0, canonicalKey: "yaw_rate")
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: defs)
        let steer = try XCTUnwrap(result.steeringAngle)
        XCTAssertEqual(steer.sampleCount, 3)
        XCTAssertEqual(steer.statistics.unit, CanonicalMetricUnit.degrees)
        XCTAssertEqual(steer.maxLeftAngleDegrees ?? -1, 95.0, accuracy: 1e-9)
        XCTAssertEqual(steer.maxRightAngleDegrees ?? -1, 120.0, accuracy: 1e-9)
        XCTAssertEqual(steer.maxAbsoluteAngleDegrees, 120.0, accuracy: 1e-9)

        let bp = try XCTUnwrap(result.brakePressure)
        XCTAssertEqual(bp.unit, CanonicalMetricUnit.kilopascals)
        XCTAssertEqual(bp.minValue, 1200.0, accuracy: 1e-9)
        XCTAssertEqual(bp.maxValue, 4800.0, accuracy: 1e-9)
        XCTAssertEqual(bp.evidence.usedPIDs.first?.definitionRevision, 4)
        XCTAssertEqual(bp.evidence.usedPIDs.first?.masterSource, .cloudkitPublic)
        XCTAssertEqual(bp.evidence.usedPIDs.first?.label, "def.brake.press")

        XCTAssertEqual(result.lateralAcceleration?.unit, CanonicalMetricUnit.metersPerSecondSquared)
        XCTAssertEqual(result.lateralAcceleration?.maxValue ?? -1, 0.85, accuracy: 1e-9)
        XCTAssertEqual(result.longitudinalAcceleration?.minValue ?? 1, -0.92, accuracy: 1e-9)
        XCTAssertEqual(result.yawRate?.unit, CanonicalMetricUnit.degreesPerSecond)
        XCTAssertEqual(result.yawRate?.latestValue ?? -1, 24.0, accuracy: 1e-9)

        let evidences = [steer.statistics.evidence, bp.evidence, result.lateralAcceleration?.evidence,
                         result.longitudinalAcceleration?.evidence, result.yawRate?.evidence].compactMap { $0 }
        let texts = evidences.flatMap { [$0.title, $0.formulaExpression] + $0.extractionConditions + $0.limitations }
        XCTAssertEqual(safetyValidator.validateAll(texts), .valid)

        // 片側操舵のみ時は反対側が nil、0 度のみ時は左右とも nil
        let leftOnly = policy.analyze(samples: [makeSample(seq: 1, offset: 0, request: steerReq, value: 40, canonicalKey: "steering_angle")])
        XCTAssertEqual(leftOnly.steeringAngle?.maxLeftAngleDegrees ?? -1, 40, accuracy: 1e-9)
        XCTAssertNil(leftOnly.steeringAngle?.maxRightAngleDegrees)

        let zeroOnly = policy.analyze(samples: [makeSample(seq: 1, offset: 0, request: steerReq, value: 0, canonicalKey: "steering_angle")])
        XCTAssertNil(zeroOnly.steeringAngle?.maxLeftAngleDegrees)
        XCTAssertNil(zeroOnly.steeringAngle?.maxRightAngleDegrees)
        XCTAssertEqual(zeroOnly.steeringAngle?.maxAbsoluteAngleDegrees ?? -1, 0, accuracy: 1e-9)
    }

    /// ブレーキスイッチの 0/1 離散 ON 回数・ON 秒数（`.highFrequencyControl`）・複数セッション集計を検証します。
    ///
    /// 責務: 立ち上がり・途絶後再観測の計数、適応ギャップ超過区間の秒数除外、セッション間非混入を確認します。
    func testBrakeSwitchDiscreteEventsAdaptiveGapAndMultiSession() throws {
        // セッション1: 1秒間隔ベース (median=1.0s -> maxGap=8.0s)
        // t=0(1), t=1(1), t=2(0.49), t=3(0.5), t=15(1: 12s gap > 8.0s なので再ONイベント), t=16(0)
        // ONサンプル: t=0,1,3,15 -> 4/6
        // ONイベント: t=0(idx0), t=3(!prevOn), t=15(dt=12 > 8.0) -> 3回
        // 信頼dt: [1, 1, 1, 0(12>8), 1, 0(tail)] -> total=4s, onSeconds=1+1+1=3s
        let s1 = DrivingBehaviorSessionInput(
            sessionID: makeSessionID(1),
            startedAt: baseDate,
            telemetrySamples: [
                makeSample(seq: 1, offset: 0, request: brakeSwReq, value: 1.0, canonicalKey: "brake_switch"),
                makeSample(seq: 2, offset: 1, request: brakeSwReq, value: 1.0, canonicalKey: "brake_switch"),
                makeSample(seq: 3, offset: 2, request: brakeSwReq, value: 0.49, canonicalKey: "brake_switch"),
                makeSample(seq: 4, offset: 3, request: brakeSwReq, value: 0.5, canonicalKey: "brake_switch"),
                makeSample(seq: 5, offset: 15, request: brakeSwReq, value: 1.0, canonicalKey: "brake_switch"),
                makeSample(seq: 6, offset: 16, request: brakeSwReq, value: 0.0, canonicalKey: "brake_switch")
            ]
        )
        // セッション2: 3秒間隔 (median=3.0s -> maxGap=10.5s), t=100(1), t=103(0) -> ON=1, event=1, onSec=3, total=3
        let s2 = DrivingBehaviorSessionInput(
            sessionID: makeSessionID(2),
            startedAt: baseDate.addingTimeInterval(100),
            telemetrySamples: [
                makeSample(seq: 1, offset: 100, request: brakeSwReq, value: 1.0, canonicalKey: "brake_switch"),
                makeSample(seq: 2, offset: 103, request: brakeSwReq, value: 0.0, canonicalKey: "brake_switch")
            ]
        )

        let result = policy.analyze(sessions: [s2, s1])
        let brake = try XCTUnwrap(result.brakeSwitch)
        XCTAssertEqual(brake.sampleCount, 8)
        XCTAssertEqual(brake.onSampleCount, 5)
        XCTAssertEqual(brake.onEventCount, 4)
        XCTAssertEqual(brake.onSampleRatio, 5.0 / 8.0, accuracy: 1e-9)
        XCTAssertEqual(brake.onTotalSeconds, 6.0, accuracy: 1e-9)
        XCTAssertEqual(brake.totalObservedSeconds, 7.0, accuracy: 1e-9)
        XCTAssertEqual(brake.medianGapSeconds ?? -1, 3.0, accuracy: 1e-9)
        XCTAssertTrue(brake.evidence.limitations.contains { $0.contains("約 3.0 秒") })

        let texts = [brake.evidence.title, brake.evidence.formulaExpression]
            + brake.evidence.extractionConditions + brake.evidence.limitations
        XCTAssertEqual(safetyValidator.validateAll(texts), .valid)
    }

    /// 4 輪車輪速の `km/h` 単位統一・近接結合による左右/前後差・安全表現を検証します。
    ///
    /// 責務: `km/h`・`mph`・`m/s`・空単位の変換、非対応単位/オーバーフロー除外、左右/前後輪速度差の算出を確認します。
    func testFourWheelSpeedsUnitNormalizationAndProximityJoinDifferences() throws {
        // FL: 60 km/h (t=0, 1.0)
        // FR: 50 mph -> 80.4672 km/h (t=0.2), 20 m/s -> 72.0 km/h (t=1.2)
        // RL: 15 m/s -> 54.0 km/h (t=0.1), blank unit 60.0 -> 60.0 km/h (t=1.1)
        // RR: 60 kph (t=0.3), 70 kmh (t=1.3), plus unsupported "rpm" & overflow "m/s"
        let samples = [
            makeSample(seq: 1, offset: 0.0, request: flReq, value: 60.0, canonicalKey: "wheel_speed_fl", unit: "km/h"),
            makeSample(seq: 2, offset: 1.0, request: flReq, value: 60.0, canonicalKey: "wheel_speed_fl", unit: "km/h"),
            makeSample(seq: 3, offset: 0.2, request: frReq, value: 50.0, canonicalKey: "wheel_speed_fr", unit: "MPH"),
            makeSample(seq: 4, offset: 1.2, request: frReq, value: 20.0, canonicalKey: "wheel_speed_fr", unit: "m/s"),
            makeSample(seq: 5, offset: 0.1, request: rlReq, value: 15.0, canonicalKey: "wheel_speed_rl", unit: "mps"),
            makeSample(seq: 6, offset: 1.1, request: rlReq, value: 60.0, canonicalKey: "wheel_speed_rl", unit: ""),
            makeSample(seq: 7, offset: 0.3, request: rrReq, value: 60.0, canonicalKey: "wheel_speed_rr", unit: "kph"),
            makeSample(seq: 8, offset: 1.3, request: rrReq, value: 70.0, canonicalKey: "wheel_speed_rr", unit: "kmh"),
            makeSample(seq: 9, offset: 2.0, request: rrReq, value: 999.0, canonicalKey: "wheel_speed_rr", unit: "rpm"),
            makeSample(seq: 10, offset: 2.5, request: rrReq, value: .greatestFiniteMagnitude, canonicalKey: "wheel_speed_rr", unit: "m/s")
        ]

        let result = policy.analyze(samples: samples)
        let ws = try XCTUnwrap(result.wheelSpeeds)
        XCTAssertEqual(ws.unifiedUnit, CanonicalMetricUnit.kilometersPerHour)
        XCTAssertEqual(ws.frontLeft?.minValue ?? -1, 60.0, accuracy: 1e-9)
        XCTAssertEqual(ws.frontRight?.maxValue ?? -1, 50.0 * 1.609344, accuracy: 1e-6)
        XCTAssertEqual(ws.rearLeft?.minValue ?? -1, 54.0, accuracy: 1e-9)
        XCTAssertEqual(ws.rearRight?.sampleCount, 2)

        // LR差: (FL-FR): |60 - 80.4672|=20.4672, |60 - 72|=12.0; (RL-RR): |54 - 60|=6.0, |60 - 70|=10.0 -> 4点
        let lr = try XCTUnwrap(ws.leftRightDifference)
        XCTAssertEqual(lr.unit, CanonicalMetricUnit.kilometersPerHour)
        XCTAssertEqual(lr.sampleCount, 4)
        XCTAssertEqual(lr.minValue, 6.0, accuracy: 1e-9)
        XCTAssertEqual(lr.maxValue, 50.0 * 1.609344 - 60.0, accuracy: 1e-6)
        XCTAssertTrue(lr.evidence.extractionConditions.contains { $0.contains("2.50 秒") })

        // FR差: (FL-RL): |60 - 54|=6.0, |60 - 60|=0.0; (FR-RR): |80.4672 - 60|=20.4672, |72 - 70|=2.0 -> 4点
        let frDiff = try XCTUnwrap(ws.frontRearDifference)
        XCTAssertEqual(frDiff.sampleCount, 4)
        XCTAssertEqual(frDiff.minValue, 0.0, accuracy: 1e-9)

        let evidences = [ws.frontLeft?.evidence, ws.frontRight?.evidence, ws.rearLeft?.evidence,
                         ws.rearRight?.evidence, lr.evidence, frDiff.evidence].compactMap { $0 }
        let texts = evidences.flatMap { [$0.title, $0.formulaExpression] + $0.extractionConditions + $0.limitations }
        XCTAssertEqual(safetyValidator.validateAll(texts), .valid)
    }

    /// 片輪欠測時・結合 0 件時の `nil` と密側 p95 超過時の `resolveJoinToleranceSeconds` 拡大（上限 4.5 秒）を検証します。
    ///
    /// 責務: 対角 2 輪のみ時やセッション跨ぎ時に差分が `nil` になること、および高 p95 時に 3.5 秒差が結合し 5.0 秒差が除外されることを確認します。
    func testWheelSpeedsAdaptiveToleranceExpansionAndMissingWheelReturnsNil() throws {
        // 対角 2 輪のみ（FL + RR）-> LR差・FR差ともに nil
        let diagonal = policy.analyze(samples: [
            makeSample(seq: 1, offset: 0, request: flReq, value: 50, canonicalKey: "wheel_speed_fl"),
            makeSample(seq: 2, offset: 0, request: rrReq, value: 52, canonicalKey: "wheel_speed_rr")
        ])
        XCTAssertNotNil(diagonal.wheelSpeeds?.frontLeft)
        XCTAssertNotNil(diagonal.wheelSpeeds?.rearRight)
        XCTAssertNil(diagonal.wheelSpeeds?.leftRightDifference)
        XCTAssertNil(diagonal.wheelSpeeds?.frontRearDifference)

        // 別セッションに分かれた FL と FR -> 結合されず LR差 nil
        let sA = DrivingBehaviorSessionInput(
            startedAt: baseDate,
            telemetrySamples: [makeSample(seq: 1, offset: 0, request: flReq, value: 60, canonicalKey: "wheel_speed_fl")]
        )
        let sB = DrivingBehaviorSessionInput(
            startedAt: baseDate.addingTimeInterval(1),
            telemetrySamples: [makeSample(seq: 2, offset: 0.1, request: frReq, value: 62, canonicalKey: "wheel_speed_fr")]
        )
        let crossSession = policy.analyze(sessions: [sA, sB])
        XCTAssertNil(crossSession.wheelSpeeds?.leftRightDifference)

        // FR (密側) に 1.0s 間隔を 18 回 + 末尾に 4.0s 間隔を 2 回入れて p95 = 4.0s -> 許容窓 4.50s
        var denseFR: [SessionTelemetrySampleInput] = []
        var offset = 0.0
        for idx in 0...20 {
            denseFR.append(makeSample(seq: Int64(idx + 1), offset: offset, request: frReq, value: 80.0, canonicalKey: "wheel_speed_fr"))
            offset += (idx >= 18) ? 4.0 : 1.0
        }
        let lastFR = offset - 4.0
        let sparseFL = [
            makeSample(seq: 100, offset: lastFR + 3.5, request: flReq, value: 75.0, canonicalKey: "wheel_speed_fl", nameKey: "  "),
            makeSample(seq: 101, offset: lastFR + 5.0, request: flReq, value: 90.0, canonicalKey: "wheel_speed_fl")
        ]
        let expanded = policy.analyze(samples: denseFR + sparseFL)
        let lr = try XCTUnwrap(expanded.wheelSpeeds?.leftRightDifference)
        XCTAssertEqual(lr.sampleCount, 1)
        XCTAssertEqual(lr.minValue, 5.0, accuracy: 1e-9)
        XCTAssertTrue(lr.evidence.extractionConditions.contains { $0.contains("4.50 秒") })
        XCTAssertTrue(lr.evidence.usedPIDs.contains { $0.request == flReq && $0.label == flReq.formattedCode })
    }

    /// `.experimental`・`.localCustom`・`isDeprecated`・NaN/Inf・値域外・対象外キーの除外を検証します。
    ///
    /// 責務: サンプルおよび定義の両側で P0/値域条件が強制され、`.communityApproved` と境界値のみ採用されることを確認します。
    func testExcludesExperimentalLocalCustomDeprecatedNonFiniteAndOutOfBounds() throws {
        let deprecatedReq = OBDPIDRequest(service: 0x22, pid: 0x1040, header: 0x7B0)
        let expDefReq = OBDPIDRequest(service: 0x22, pid: 0x1041, header: 0x7B0)
        let localDefReq = OBDPIDRequest(service: 0x22, pid: 0x1042, header: 0x7B0)
        let boundedDefReq = OBDPIDRequest(service: 0x22, pid: 0x1043, header: 0x7B0)
        let engineReq = OBDPIDRequest(service: 0x01, pid: 0x0C)

        let defs: [OBDPIDRequest: OBDPIDDefinition] = [
            deprecatedReq: makeDefinition(request: deprecatedReq, canonicalKey: "yaw_rate", isDeprecated: true),
            expDefReq: makeDefinition(request: expDefReq, canonicalKey: "yaw_rate", status: .experimental),
            localDefReq: makeDefinition(request: localDefReq, canonicalKey: "yaw_rate", origin: .localCustom),
            boundedDefReq: makeDefinition(request: boundedDefReq, canonicalKey: "yaw_rate", minVal: -100, maxVal: 100)
        ]

        let nanDate = SessionTelemetrySampleInput(
            sequence: 99, observedAt: Date(timeIntervalSinceReferenceDate: .nan),
            request: yawReq, value: 10, canonicalMetricKey: "yaw_rate"
        )
        let samples = [
            nanDate,
            makeSample(seq: 1, offset: 0, request: yawReq, value: 10, canonicalKey: "yaw_rate", status: .experimental),
            makeSample(seq: 2, offset: 1, request: yawReq, value: 10, canonicalKey: "yaw_rate", origin: .localCustom),
            makeSample(seq: 3, offset: 2, request: yawReq, value: 10, canonicalKey: "yaw_rate", isDecodable: false),
            makeSample(seq: 4, offset: 3, request: yawReq, value: nil, canonicalKey: "yaw_rate"),
            makeSample(seq: 5, offset: 4, request: yawReq, value: .nan, canonicalKey: "yaw_rate"),
            makeSample(seq: 6, offset: 5, request: yawReq, value: .infinity, canonicalKey: "yaw_rate"),
            makeSample(seq: 7, offset: 6, request: deprecatedReq, value: 10, canonicalKey: "yaw_rate"),
            makeSample(seq: 8, offset: 7, request: expDefReq, value: 10, canonicalKey: "yaw_rate"),
            makeSample(seq: 9, offset: 8, request: localDefReq, value: 10, canonicalKey: "yaw_rate"),
            makeSample(seq: 10, offset: 9, request: boundedDefReq, value: -100.1, canonicalKey: nil),
            makeSample(seq: 11, offset: 10, request: boundedDefReq, value: 100.1, canonicalKey: nil),
            makeSample(seq: 12, offset: 11, request: engineReq, value: 2500, canonicalKey: "engine_speed"),
            makeSample(seq: 13, offset: 12, request: yawReq, value: 50, canonicalKey: "unknown_key"),
            makeSample(
                seq: 14, offset: 13, request: boundedDefReq, value: -100.0,
                canonicalKey: nil, minVal: .nan, maxVal: .infinity, origin: .communityApproved
            ),
            makeSample(
                seq: 15, offset: 14, request: boundedDefReq, value: 100.0,
                canonicalKey: nil, minVal: -100, maxVal: 100, origin: .communityApproved
            )
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: defs)
        let yaw = try XCTUnwrap(result.yawRate)
        XCTAssertEqual(yaw.sampleCount, 2)
        XCTAssertEqual(yaw.minValue, -100.0, accuracy: 1e-9)
        XCTAssertEqual(yaw.maxValue, 100.0, accuracy: 1e-9)
        XCTAssertEqual(yaw.latestValue ?? 0, 100.0, accuracy: 1e-9)
    }

    /// 複数セッション整列および同一時刻サンプルの決定論的タイブレークを検証します。
    ///
    /// 責務: 開始時刻同値時の `sessionID` 昇順と同一時刻・同セッション内 `sequence` 昇順で `latestValue` が決定論的であることを確認します。
    func testMultiSessionOrderingAndDeterministicTieBreaking() throws {
        let sNil = DrivingBehaviorSessionInput(
            sessionID: nil, startedAt: baseDate,
            telemetrySamples: [makeSample(seq: 10, offset: 0, request: brakePressReq, value: 100, canonicalKey: "brake_pressure")]
        )
        let sID1 = DrivingBehaviorSessionInput(
            sessionID: makeSessionID(1), startedAt: baseDate,
            telemetrySamples: [
                makeSample(seq: 5, offset: 0, request: brakePressReq, value: 200, canonicalKey: "brake_pressure"),
                makeSample(seq: 2, offset: 0, request: brakePressReq, value: 150, canonicalKey: "brake_pressure")
            ]
        )
        let sID2 = DrivingBehaviorSessionInput(
            sessionID: makeSessionID(2), startedAt: baseDate,
            telemetrySamples: [makeSample(seq: 1, offset: 0, request: brakePressReq, value: 300, canonicalKey: "brake_pressure")]
        )

        let result = policy.analyze(sessions: [sID2, sID1, sNil])
        let bp = try XCTUnwrap(result.brakePressure)
        XCTAssertEqual(bp.sampleCount, 4)
        XCTAssertEqual(bp.latestValue ?? -1, 300.0, accuracy: 1e-9)
    }
}
