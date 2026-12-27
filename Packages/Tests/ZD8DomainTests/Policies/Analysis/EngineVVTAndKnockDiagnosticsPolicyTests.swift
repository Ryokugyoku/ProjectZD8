import Foundation
import XCTest
@testable import ZD8Domain

/// `EngineVVTAndKnockDiagnosticsPolicy` の VVT 統計・異密度結合偏差・ノック観察・P0 境界を検証します。
final class EngineVVTAndKnockDiagnosticsPolicyTests: XCTestCase {
    private let policy = EngineVVTAndKnockDiagnosticsPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 5_000_000)

    /// テスト用の観測サンプルを生成します。
    ///
    /// 責務: `SessionTelemetrySampleInput` を指定属性で簡潔に構築します。
    private func makeSample(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        nameKey: String? = nil,
        unit: String? = nil,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        canonicalMetricKey: String? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDecodable: Bool = true,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            request: request,
            nameKey: nameKey,
            value: value,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            canonicalMetricKey: canonicalMetricKey,
            verificationStatus: verificationStatus,
            isDecodable: isDecodable,
            originKind: originKind
        )
    }

    /// テスト用の PID 定義を生成します。
    ///
    /// 責務: 解決済み `OBDPIDDefinition` を必要な属性付きで構築します。
    private func makeDefinition(
        request: OBDPIDRequest,
        canonicalMetricKey: String? = nil,
        nameKey: String = "obd.pid.vvt.test",
        unit: String = "°",
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        masterSource: OBDPIDMasterSource = .cloudkitPublic,
        revision: Int = 2,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service,
            pid: request.pid,
            header: request.header,
            canonicalMetricKey: canonicalMetricKey,
            nameKey: nameKey,
            requiredByteCount: 2,
            formula: "A",
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            verificationStatus: verificationStatus,
            isDeprecated: isDeprecated,
            masterSource: masterSource,
            sourceURI: "https://example.invalid/pid",
            revision: revision,
            originKind: originKind
        )
    }

    /// 空入力時の 0 件非ゼロ化防御と負値クランプを検証します。
    ///
    /// 責務: サンプル 0 件時に全チャネル・ノック観察が `nil` となり、負数入力が 0 へ正規化されることを確認します。
    func testEmptySamplesAndNegativeClamping() {
        let result = policy.analyze(samples: [])
        XCTAssertFalse(result.hasAnyObservedData)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 0)
        XCTAssertEqual(result.allChannels.map(\.channel), [.intakeBank1, .exhaustBank1, .intakeBank2, .exhaustBank2])
        for channel in result.allChannels {
            XCTAssertFalse(channel.isObserved)
            XCTAssertNil(channel.actual)
            XCTAssertNil(channel.target)
            XCTAssertNil(channel.deviation)
        }
        XCTAssertNil(result.knock.correction)
        XCTAssertNil(result.knock.retard)
        XCTAssertFalse(result.knock.hasAnyKnockEvent)
        XCTAssertEqual(result.knock.totalSampleCount, 0)

        let dummySummary = EngineVVTAndKnockDiagnosticsPolicy.MetricSummary(
            sampleCount: 1, minimum: 0, median: 0, p95: 0, maximum: 0, latestValue: 0, unit: "°",
            medianGapSeconds: nil, definitionRevision: nil, originKind: .officialAdmin,
            evidence: CalculationEvidenceDescriptor(title: "t", formulaExpression: "f", sampleCount: 1)
        )
        let clampedKnock = EngineVVTAndKnockDiagnosticsPolicy.KnockMetricObservation(
            canonicalMetricKey: .knockRetard, summary: dummySummary, nonZeroSampleCount: -4
        )
        XCTAssertEqual(clampedKnock.nonZeroSampleCount, 0)
        XCTAssertFalse(clampedKnock.hasObservedEvent)

        let clampedResult = EngineVVTAndKnockDiagnosticsPolicy.Result(
            intakeBank1: result.intakeBank1, exhaustBank1: result.exhaustBank1,
            intakeBank2: result.intakeBank2, exhaustBank2: result.exhaustBank2,
            knock: result.knock, excludedUnverifiedOrLocalCount: -9
        )
        XCTAssertEqual(clampedResult.excludedUnverifiedOrLocalCount, 0)
    }

    /// 4 チャネルの VVT 統計・題名識別・Bank2 の目標角非対応を検証します。
    ///
    /// 責務: 実角/目標角のタイトルキー区別と、Bank2 で実角のみ統計化されることを確認します。
    func testVVTChannelsActualTargetTitlesAndBank2Support() throws {
        let in1Act = OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0)
        let in1Tgt = OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0)
        let ex1Act = OBDPIDRequest(service: 0x22, pid: 0x1012, header: 0x7E0)
        let ex1Tgt = OBDPIDRequest(service: 0x22, pid: 0x1013, header: 0x7E0)
        let in2Act = OBDPIDRequest(service: 0x22, pid: 0x1014, header: 0x7E0)
        let ex2Act = OBDPIDRequest(service: 0x22, pid: 0x1015, header: 0x7E0)

        let samples = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: in1Act, value: 10.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 2, offsetSeconds: 1.0, request: in1Act, value: 20.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 3, offsetSeconds: 0.0, request: in1Tgt, value: 12.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeTargetBank1.rawValue),
            makeSample(sequence: 4, offsetSeconds: 1.0, request: in1Tgt, value: 18.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeTargetBank1.rawValue),
            makeSample(sequence: 5, offsetSeconds: 0.0, request: ex1Act, value: 5.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustAngleBank1.rawValue),
            makeSample(sequence: 6, offsetSeconds: 0.5, request: ex1Tgt, value: 8.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustTargetBank1.rawValue),
            makeSample(sequence: 7, offsetSeconds: 0.0, request: in2Act, value: 11.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank2.rawValue),
            makeSample(sequence: 8, offsetSeconds: 0.0, request: ex2Act, value: 6.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustAngleBank2.rawValue)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertTrue(result.hasAnyObservedData)
        XCTAssertEqual(result.intakeBank1.actual?.evidence.title, "analysis.engine.vvt.intake_bank1.title.actual")
        XCTAssertEqual(result.intakeBank1.target?.evidence.title, "analysis.engine.vvt.intake_bank1.title.target")
        XCTAssertEqual(result.intakeBank1.deviation?.evidence.title, "analysis.engine.vvt.intake_bank1.title.deviation")
        XCTAssertEqual(result.exhaustBank1.actual?.evidence.title, "analysis.engine.vvt.exhaust_bank1.title.actual")
        XCTAssertEqual(result.exhaustBank1.target?.evidence.title, "analysis.engine.vvt.exhaust_bank1.title.target")
        XCTAssertEqual(result.exhaustBank1.deviation?.evidence.title, "analysis.engine.vvt.exhaust_bank1.title.deviation")
        XCTAssertEqual(result.intakeBank2.actual?.latestValue, 11.0)
        XCTAssertNil(result.intakeBank2.target)
        XCTAssertNil(result.intakeBank2.deviation)
        XCTAssertEqual(result.exhaustBank2.actual?.latestValue, 6.0)
        XCTAssertNil(result.exhaustBank2.target)
        XCTAssertNil(result.exhaustBank2.deviation)
        XCTAssertTrue(result.allChannels.allSatisfy(\.isObserved))
    }

    /// VVT 異密度近接結合の `resolveJoinToleranceSeconds`（既定 2.5 秒・拡大最大 4.5 秒）と双方向疎密を検証します。
    ///
    /// 責務: target 疎/actual 密および逆パターンで二分探索最近傍結合が正しく偏差を算出し、安全表現を持つことを確認します。
    func testVVTDeviationAdaptiveJoinToleranceAndSparseDirections() throws {
        let inAct = OBDPIDRequest(service: 0x22, pid: 0x1020, header: 0x7E0)
        let inTgt = OBDPIDRequest(service: 0x22, pid: 0x1021, header: 0x7E0)
        let exAct = OBDPIDRequest(service: 0x22, pid: 0x1022, header: 0x7E0)
        let exTgt = OBDPIDRequest(service: 0x22, pid: 0x1023, header: 0x7E0)

        // intakeBank1: target 疎 (3件), actual 密 (間隔 1.0s <= 2.5s -> tolerance = 2.5s)
        // t=-0.5 -> nearest t=0.0 (+1.0), t=0.1 -> nearest t=0.0 (+2.0), t=2.8 -> nearest t=3.0 (-4.0)
        var samples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: inAct, value: 10.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 2, offsetSeconds: 1.0, request: inAct, value: 15.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 3, offsetSeconds: 2.0, request: inAct, value: 20.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 4, offsetSeconds: 3.0, request: inAct, value: 22.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 5, offsetSeconds: 0.1, request: inTgt, value: 12.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeTargetBank1.rawValue),
            makeSample(sequence: 6, offsetSeconds: 2.8, request: inTgt, value: 18.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeTargetBank1.rawValue),
            // exhaustBank1: actual 疎 (1件), target 密 (間隔 3.0s > 2.5s -> tolerance = min(3.6, 4.5) = 3.6s)
            // actual t=3.2 (value=9.0), nearest target t=3.0 (value=12.0), diff = 12.0 - 9.0 = +3.0
            makeSample(sequence: 7, offsetSeconds: 0.0, request: exTgt, value: 5.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustTargetBank1.rawValue),
            makeSample(sequence: 8, offsetSeconds: 3.0, request: exTgt, value: 12.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustTargetBank1.rawValue),
            makeSample(sequence: 9, offsetSeconds: 6.0, request: exTgt, value: 15.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustTargetBank1.rawValue),
            makeSample(sequence: 10, offsetSeconds: 3.2, request: exAct, value: 9.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustAngleBank1.rawValue)
        ]
        // 先頭より前の時刻（t=-0.5）にもう1件追加し low == 0 分岐も検証 (nearest t=0.0, diff = 11.0 - 10.0 = +1.0)
        samples.append(makeSample(
            sequence: 11, offsetSeconds: -0.5, request: inTgt, value: 11.0,
            canonicalMetricKey: CanonicalMetricKey.vvtIntakeTargetBank1.rawValue
        ))

        let result = policy.analyze(samples: samples)
        let inDev = try XCTUnwrap(result.intakeBank1.deviation)
        XCTAssertEqual(inDev.pairedSampleCount, 3)
        XCTAssertEqual(inDev.joinToleranceSeconds, 2.5, accuracy: 1e-9)
        XCTAssertEqual(inDev.meanSignedDeviationDegrees, -1.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(inDev.meanAbsoluteDeviationDegrees, 7.0 / 3.0, accuracy: 1e-9)
        XCTAssertEqual(inDev.maximumAbsoluteDeviationDegrees, 4.0, accuracy: 1e-9)
        XCTAssertEqual(inDev.p95AbsoluteDeviationDegrees, 3.8, accuracy: 1e-9)
        XCTAssertEqual(inDev.evidence.referenceThresholds.first?.valueText, "2.50 s")
        XCTAssertTrue(inDev.evidence.limitations.contains(where: { $0.contains("良否断定を行うものではありません") }))

        let exDev = try XCTUnwrap(result.exhaustBank1.deviation)
        XCTAssertEqual(exDev.pairedSampleCount, 1)
        XCTAssertEqual(exDev.joinToleranceSeconds, 3.6, accuracy: 1e-9)
        XCTAssertEqual(exDev.meanSignedDeviationDegrees, 3.0, accuracy: 1e-9)
    }

    /// 許容窓外で結合 0 件時および片側のみ観測時に `deviation` が `nil` になることを検証します。
    ///
    /// 責務: 0 件時に 0 へ潰さず `nil` を返し、`isObserved` が片側観測で `true` を保つことを確認します。
    func testVVTDeviationZeroPairedReturnsNilAndSingleSideObserved() {
        let inAct = OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7E0)
        let inTgt = OBDPIDRequest(service: 0x22, pid: 0x1031, header: 0x7E0)
        let exTgt = OBDPIDRequest(service: 0x22, pid: 0x1032, header: 0x7E0)

        let samples = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: inAct, value: 10.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            makeSample(sequence: 2, offsetSeconds: 1.0, request: inAct, value: 12.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue),
            // 許容窓 2.5s を超える 20.0s 離隔
            makeSample(sequence: 3, offsetSeconds: 20.0, request: inTgt, value: 15.0, canonicalMetricKey: CanonicalMetricKey.vvtIntakeTargetBank1.rawValue),
            // exhaustBank1 は目標角のみ
            makeSample(sequence: 4, offsetSeconds: 0.0, request: exTgt, value: 8.0, canonicalMetricKey: CanonicalMetricKey.vvtExhaustTargetBank1.rawValue)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertTrue(result.intakeBank1.isObserved)
        XCTAssertNotNil(result.intakeBank1.actual)
        XCTAssertNotNil(result.intakeBank1.target)
        XCTAssertNil(result.intakeBank1.deviation)
        XCTAssertTrue(result.exhaustBank1.isObserved)
        XCTAssertNil(result.exhaustBank1.actual)
        XCTAssertNotNil(result.exhaustBank1.target)
        XCTAssertNil(result.exhaustBank1.deviation)
    }

    /// ノック補正およびノック遅角のイベント集計と非ゼロしきい値判定を検証します。
    ///
    /// 責務: 微小ノイズ（`<= 1e-6`）を非イベント扱いとし、正負の非ゼロ値でイベント件数が計上されることを確認します。
    func testKnockCorrectionAndRetardEvents() throws {
        let corrReq = OBDPIDRequest(service: 0x22, pid: 0x1040, header: 0x7E0)
        let retReq = OBDPIDRequest(service: 0x22, pid: 0x1041, header: 0x7E0)

        let zeroOnlyResult = policy.analyze(samples: [
            makeSample(sequence: 1, offsetSeconds: 0, request: corrReq, value: 0.0, canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue),
            makeSample(sequence: 2, offsetSeconds: 1, request: corrReq, value: 5e-7, canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue)
        ])
        XCTAssertTrue(zeroOnlyResult.hasAnyObservedData)
        XCTAssertFalse(zeroOnlyResult.knock.hasAnyKnockEvent)
        XCTAssertEqual(zeroOnlyResult.knock.totalSampleCount, 2)
        XCTAssertEqual(zeroOnlyResult.knock.correction?.nonZeroSampleCount, 0)
        XCTAssertEqual(zeroOnlyResult.knock.correction?.hasObservedEvent, false)
        XCTAssertNil(zeroOnlyResult.knock.retard)

        let activeResult = policy.analyze(samples: [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: corrReq, value: 0.0, canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue),
            makeSample(sequence: 2, offsetSeconds: 0.2, request: corrReq, value: -3.5, canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue),
            makeSample(sequence: 3, offsetSeconds: 0.4, request: corrReq, value: -1.5, canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue),
            makeSample(sequence: 4, offsetSeconds: 0.0, request: retReq, value: 2.0, canonicalMetricKey: CanonicalMetricKey.knockRetard.rawValue)
        ])
        let corr = try XCTUnwrap(activeResult.knock.correction)
        let ret = try XCTUnwrap(activeResult.knock.retard)
        XCTAssertEqual(corr.summary.evidence.title, "analysis.engine.knock.correction.title")
        XCTAssertEqual(ret.summary.evidence.title, "analysis.engine.knock.retard.title")
        XCTAssertEqual(corr.nonZeroSampleCount, 2)
        XCTAssertEqual(corr.summary.minimum, -3.5)
        XCTAssertEqual(corr.summary.latestValue, -1.5)
        XCTAssertEqual(ret.nonZeroSampleCount, 1)
        XCTAssertTrue(activeResult.knock.hasAnyKnockEvent)
        XCTAssertEqual(activeResult.knock.totalSampleCount, 4)
    }

    /// 対象 PID 先決計上・P0 境界除外・非有限/範囲外除外・定義フォールバック・安全表現を検証します。
    ///
    /// 責務: 対象外 PID が除外件数に混入せず、対象 PID の不適格データのみが適切に除外・計上されることを確認します。
    func testP0TargetFirstExclusionAndBoundsAndSafetyLimitations() throws {
        let knockReq = OBDPIDRequest(service: 0x22, pid: 0x1050, header: 0x7E0)
        let defBlockedReq = OBDPIDRequest(service: 0x22, pid: 0x1051, header: 0x7E0)
        let deprecatedReq = OBDPIDRequest(service: 0x22, pid: 0x1052, header: 0x7E0)
        let otherSystemReq = OBDPIDRequest(service: 0x01, pid: 0x05)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            knockReq: makeDefinition(
                request: knockReq, canonicalMetricKey: CanonicalMetricKey.knockCorrection.rawValue,
                nameKey: "obd.pid.knock_corr", unit: "°", minimumValue: -20.0, maximumValue: 20.0,
                masterSource: .cloudkitPublic, revision: 7, originKind: .communityApproved
            ),
            defBlockedReq: makeDefinition(
                request: defBlockedReq, canonicalMetricKey: CanonicalMetricKey.vvtIntakeAngleBank1.rawValue,
                verificationStatus: .verified, originKind: .localCustom
            ),
            deprecatedReq: makeDefinition(
                request: deprecatedReq, canonicalMetricKey: CanonicalMetricKey.knockRetard.rawValue,
                verificationStatus: .verified, isDeprecated: true, originKind: .officialAdmin
            ),
            otherSystemReq: makeDefinition(
                request: otherSystemReq, canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                verificationStatus: .experimental, originKind: .localCustom
            )
        ]

        let samples: [SessionTelemetrySampleInput] = [
            // 対象外 PID の .experimental / .localCustom -> excludedUnverifiedOrLocalCount に計上しない
            makeSample(
                sequence: 1, offsetSeconds: 0, request: otherSystemReq, value: 90.0,
                canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                verificationStatus: .experimental, originKind: .localCustom
            ),
            makeSample(sequence: 2, offsetSeconds: 0, request: knockReq, value: -1.0, verificationStatus: .experimental),
            makeSample(sequence: 3, offsetSeconds: 0, request: knockReq, value: -2.0, originKind: .localCustom),
            makeSample(sequence: 4, offsetSeconds: 0, request: defBlockedReq, value: 5.0),
            makeSample(sequence: 5, offsetSeconds: 0, request: deprecatedReq, value: 1.0),
            // 非有限・未デコード・範囲外 -> 統計除外（P0カウント対象外）
            makeSample(sequence: 6, offsetSeconds: 1, request: knockReq, value: .nan),
            makeSample(sequence: 7, offsetSeconds: 1, request: knockReq, value: .infinity),
            makeSample(sequence: 8, offsetSeconds: 1, request: knockReq, value: nil),
            makeSample(sequence: 9, offsetSeconds: 1, request: knockReq, value: -1.0, isDecodable: false),
            makeSample(sequence: 10, offsetSeconds: 1, request: knockReq, value: -25.0),
            makeSample(sequence: 11, offsetSeconds: 1, request: knockReq, value: 25.0),
            // 有効（同一時刻は sequence 順）
            makeSample(sequence: 13, offsetSeconds: 2.0, request: knockReq, value: -4.0),
            makeSample(sequence: 12, offsetSeconds: 2.0, request: knockReq, value: -2.0)
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 4)
        let corr = try XCTUnwrap(result.knock.correction)
        XCTAssertEqual(corr.summary.sampleCount, 2)
        XCTAssertEqual(corr.summary.latestValue, -4.0)
        XCTAssertEqual(corr.summary.definitionRevision, 7)
        XCTAssertEqual(corr.summary.originKind, .communityApproved)
        XCTAssertEqual(corr.summary.unit, "°")
        XCTAssertEqual(corr.summary.evidence.usedPIDs.first?.label, "obd.pid.knock_corr")
        XCTAssertTrue(corr.summary.evidence.limitations.contains(where: { $0.contains("良否断定を行うものではありません") }))
    }

    /// `analyze(sessions:)` がセッション跨ぎ VVT 誤結合とセッション間ギャップ汚染を防ぐことを検証します。
    ///
    /// 責務: 別セッションの近接時刻サンプルが偏差結合されず、セッション間大空白があっても許容窓と中央間隔が汚染されないことを確認します。
    func testAnalyzeSessionsPreventsCrossSessionVVTDeviationAndGapPollution() throws {
        let inAct = OBDPIDRequest(service: 0x22, pid: 0x1060, header: 0x7E0)
        let inTgt = OBDPIDRequest(service: 0x22, pid: 0x1061, header: 0x7E0)
        let knockReq = OBDPIDRequest(service: 0x22, pid: 0x1062, header: 0x7E0)
        let actKey = CanonicalMetricKey.vvtIntakeAngleBank1.rawValue
        let tgtKey = CanonicalMetricKey.vvtIntakeTargetBank1.rawValue
        let knockKey = CanonicalMetricKey.knockRetard.rawValue

        // セッション1は actual のみ (t=0, 1)、セッション2は target のみ (t=1.5) -> 0.5秒差でもセッション跨ぎ結合しない
        let crossBlocked = policy.analyze(sessions: [
            [
                makeSample(sequence: 1, offsetSeconds: 0.0, request: inAct, value: 10.0, canonicalMetricKey: actKey),
                makeSample(sequence: 2, offsetSeconds: 1.0, request: inAct, value: 12.0, canonicalMetricKey: actKey)
            ],
            [
                makeSample(sequence: 3, offsetSeconds: 1.5, request: inTgt, value: 20.0, canonicalMetricKey: tgtKey)
            ]
        ])
        XCTAssertNil(crossBlocked.intakeBank1.deviation)

        // 各セッション内でペアが揃う場合、セッション間3時間空白でも tolerance=2.5s・medianGap=1.0s を維持
        let session1 = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: inAct, value: 10.0, canonicalMetricKey: actKey),
            makeSample(sequence: 2, offsetSeconds: 1.0, request: inAct, value: 14.0, canonicalMetricKey: actKey),
            makeSample(sequence: 3, offsetSeconds: 0.1, request: inTgt, value: 12.0, canonicalMetricKey: tgtKey),
            makeSample(sequence: 4, offsetSeconds: 1.1, request: inTgt, value: 15.0, canonicalMetricKey: tgtKey),
            makeSample(sequence: 5, offsetSeconds: 0.0, request: knockReq, value: -1.0, canonicalMetricKey: knockKey),
            makeSample(sequence: 6, offsetSeconds: 1.0, request: knockReq, value: -2.0, canonicalMetricKey: knockKey)
        ]
        let session2 = [
            makeSample(sequence: 7, offsetSeconds: 10_800.0, request: inAct, value: 20.0, canonicalMetricKey: actKey),
            makeSample(sequence: 8, offsetSeconds: 10_801.0, request: inAct, value: 22.0, canonicalMetricKey: actKey),
            makeSample(sequence: 9, offsetSeconds: 10_800.1, request: inTgt, value: 21.0, canonicalMetricKey: tgtKey),
            makeSample(sequence: 10, offsetSeconds: 10_801.1, request: inTgt, value: 23.0, canonicalMetricKey: tgtKey),
            makeSample(sequence: 11, offsetSeconds: 10_800.0, request: knockReq, value: 0.0, canonicalMetricKey: knockKey),
            makeSample(sequence: 12, offsetSeconds: 10_801.0, request: knockReq, value: -3.0, canonicalMetricKey: knockKey)
        ]

        let multi = policy.analyze(sessions: [session1, session2])
        let deviation = try XCTUnwrap(multi.intakeBank1.deviation)
        XCTAssertEqual(deviation.pairedSampleCount, 4)
        XCTAssertEqual(deviation.joinToleranceSeconds, 2.5, accuracy: 1e-9)
        XCTAssertEqual(multi.intakeBank1.actual?.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(multi.knock.retard?.summary.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(policy.analyze(samples: session1), policy.analyze(sessions: [session1]))
    }
}
