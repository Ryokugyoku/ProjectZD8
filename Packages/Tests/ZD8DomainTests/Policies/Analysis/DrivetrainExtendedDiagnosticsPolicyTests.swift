import Foundation
import XCTest
@testable import ZD8Domain

/// `DrivetrainExtendedDiagnosticsPolicy` および `DrivetrainExtendedDiagnosticsResult` を検証します。
final class DrivetrainExtendedDiagnosticsPolicyTests: XCTestCase {
    private let policy = DrivetrainExtendedDiagnosticsPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 2_000_000)
    private let standardEngine = OBDPIDRequest(service: 0x01, pid: 0x0C)
    private let turbinePID = OBDPIDRequest(service: 0x22, pid: 0x10E0, header: 0x7A3)
    private let gearPID = OBDPIDRequest(service: 0x22, pid: 0x10F0, header: 0x7A3)
    private let shiftPID = OBDPIDRequest(service: 0x22, pid: 0x10F1, header: 0x7A3)
    private let clutchPID = OBDPIDRequest(service: 0x22, pid: 0x10F2, header: 0x7A3)
    private let lockupPID = OBDPIDRequest(service: 0x22, pid: 0x10F3, header: 0x7A3)
    private let linePressurePID = OBDPIDRequest(service: 0x22, pid: 0x10F4, header: 0x7A3)

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: 基準時刻オフセットと P0 フラグを指定した観測サンプルを構築します。
    private func makeSample(
        seq: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        canonicalKey: String?,
        nameKey: String? = nil,
        unit: String? = nil,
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
    /// 責務: 拡張 PID 定義の検証状態・廃止フラグ・値域・メタデータを構成します。
    private func makeDef(
        request: OBDPIDRequest,
        canonicalKey: String? = nil,
        nameKey: String = "obd.pid.test",
        unit: String = "unit",
        minVal: Double? = nil,
        maxVal: Double? = nil,
        status: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        origin: OBDPIDOriginKind = .officialAdmin,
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
            masterSource: .bundled,
            sourceURI: "https://example.invalid/pid",
            revision: revision,
            originKind: origin
        )
    }

    /// 空入力・疎側 0 件・結合 0 件時の空結果および `hasAnyObservation` を検証します。
    ///
    /// 責務: 疎側 `turbine_speed` が 0 件時は空結果となり、結合不可時は統計が `nil` になることを確認します。
    func testEmptyAndSparseZeroSamplesReturnEmptyOrNilResult() {
        let empty = policy.analyze(samples: [])
        XCTAssertFalse(empty.hasAnyObservation)
        XCTAssertNil(empty.torqueConverter)
        XCTAssertNil(empty.gearPosition)
        XCTAssertNil(empty.shiftPosition)
        XCTAssertNil(empty.clutchSwitch)
        XCTAssertNil(empty.lockupClutchState)
        XCTAssertNil(empty.linePressure)

        let tcEmpty = policy.analyzeTorqueConverter(samples: [])
        XCTAssertTrue(tcEmpty.isEmpty)
        XCTAssertEqual(tcEmpty.sparseSampleCount, 0)
        XCTAssertEqual(tcEmpty.joinedPairCount, 0)
        XCTAssertEqual(tcEmpty.toleranceSeconds, 2.5, accuracy: 1e-9)
        XCTAssertTrue(tcEmpty.evidence.usedPIDs.isEmpty)

        let engineOnlySamples = [
            makeSample(seq: 1, offset: 0, request: standardEngine, value: 1800, canonicalKey: nil)
        ]
        let engineOnly = policy.analyze(samples: engineOnlySamples)
        XCTAssertFalse(engineOnly.hasAnyObservation)
        let tcEngineOnly = policy.analyzeTorqueConverter(samples: engineOnlySamples)
        XCTAssertTrue(tcEngineOnly.isEmpty)
        XCTAssertEqual(tcEngineOnly.evidence.usedPIDs.map(\.request), [standardEngine])

        let unjoinedSamples = [
            makeSample(seq: 1, offset: 0, request: turbinePID, value: 1200, canonicalKey: "turbine_speed"),
            makeSample(seq: 2, offset: 10, request: standardEngine, value: 1500, canonicalKey: nil)
        ]
        let unjoined = policy.analyze(samples: unjoinedSamples)
        XCTAssertTrue(unjoined.hasAnyObservation)
        XCTAssertEqual(unjoined.torqueConverter?.isEmpty, false)
        XCTAssertEqual(unjoined.torqueConverter?.sparseSampleCount, 1)
        XCTAssertEqual(unjoined.torqueConverter?.joinedPairCount, 0)
        XCTAssertNil(unjoined.torqueConverter?.speedRatioStatistics)
        XCTAssertNil(unjoined.torqueConverter?.slipRPMStatistics)
        XCTAssertTrue(
            unjoined.torqueConverter?.evidence.limitations.contains {
                $0.contains("結合可能なペアが 0 件のため")
            } ?? false
        )
    }

    /// 10 秒間隔 `turbine_speed` × 1.3 秒間隔 `engine_speed` の二分探索結合と通常許容窓 2.5 秒を検証します。
    ///
    /// 責務: 異密度結合の最近傍時刻照合・速度比・スリップ回転差・`extractionConditions` 記録を確認します。
    func testSparseTurbineJoinWith1300msEngineUsesDefault2500msWindow() {
        var samples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        // 密側 engine_speed (1.3s 間隔): 0, 1.3, 2.6, ..., 31.2 (25 点)
        for idx in 0...24 {
            let offset = Double(idx) * 1.3
            let rpm = 1500.0 + Double(idx) * 20.0
            samples.append(makeSample(seq: seq, offset: offset, request: standardEngine, value: rpm, canonicalKey: nil))
            seq += 1
        }
        // 疎側 turbine_speed (10s 間隔): 0, 10, 20, 30
        // 最寄り密側: t=0 -> 0.0s (1500), t=10 -> 10.4s (idx 8 = 1660), t=20 -> 19.5s (idx 15 = 1800), t=30 -> 29.9s (idx 23 = 1960)
        let turbineOffsets: [(TimeInterval, Double)] = [(0, 1200), (10, 1400), (20, 1500), (30, 1700)]
        for (offset, rpm) in turbineOffsets {
            samples.append(
                makeSample(seq: seq, offset: offset, request: turbinePID, value: rpm, canonicalKey: "turbine_speed", nameKey: "tc.turbine")
            )
            seq += 1
        }

        let result = policy.analyze(samples: samples)
        let tc = result.torqueConverter
        XCTAssertNotNil(tc)
        XCTAssertEqual(tc?.sparseSampleCount, 4)
        XCTAssertEqual(tc?.joinedPairCount, 4)
        XCTAssertEqual(tc?.toleranceSeconds ?? -1, 2.5, accuracy: 1e-9)
        XCTAssertEqual(tc?.joinedSamples.map(\.engineSpeedRPM) ?? [], [1500, 1660, 1800, 1960])
        XCTAssertEqual(tc?.joinedSamples[1].speedRatio ?? -1, 1400.0 / 1660.0, accuracy: 1e-9)
        XCTAssertEqual(tc?.joinedSamples[1].slipRPM ?? -1, 260.0, accuracy: 1e-9)
        XCTAssertEqual(tc?.speedRatioStatistics?.sampleCount, 4)
        XCTAssertEqual(tc?.slipRPMStatistics?.minimum ?? -1, 260.0, accuracy: 1e-9)
        XCTAssertEqual(tc?.slipRPMStatistics?.maximum ?? -1, 300.0, accuracy: 1e-9)
        XCTAssertTrue(tc?.evidence.extractionConditions.contains { $0.contains("実採用結合許容窓: 2.50 秒") } ?? false)
        XCTAssertTrue(tc?.evidence.extractionConditions.contains { $0.contains("密側 engine_speed 実測 p95 間隔: 1.30 秒") } ?? false)
        XCTAssertEqual(tc?.evidence.referenceThresholds.first?.valueText, "2.50 s")
    }

    /// 密側 p95 が 2.5 秒を超える重負荷時に許容窓が上限 4.5 秒まで拡大し、根拠へ記録されることを検証します。
    ///
    /// 責務: p95 超過時の結合許容窓拡大（上限 4.5s）と通常窓外の境界サンプル結合・超過サンプル除外を確認します。
    func testTorqueConverterExpandsWindowUpTo4500msOnHighDenseP95() {
        var samples: [SessionTelemetrySampleInput] = []
        var seq: Int64 = 1
        var currentOffset = 0.0
        // 1.3s 間隔を 18 回、末尾に 4.0s 間隔を 2 回入れて p95 = 4.0s (4.0 * 1.2 = 4.8 -> 上限 4.5s)
        for idx in 0...20 {
            samples.append(makeSample(seq: seq, offset: currentOffset, request: standardEngine, value: 2000, canonicalKey: nil))
            seq += 1
            currentOffset += (idx >= 18) ? 4.0 : 1.3
        }
        let lastEngineOffset = currentOffset - 4.0
        // 直近 4.0s 空白の中間 (lastEngineOffset - 2.0) ではなく、末尾から +3.0s（2.5s超・4.5s以内）と +5.0s（4.5s超）
        samples.append(makeSample(seq: seq, offset: lastEngineOffset + 3.0, request: turbinePID, value: 1600, canonicalKey: "turbine_speed"))
        samples.append(makeSample(seq: seq + 1, offset: lastEngineOffset + 5.0, request: turbinePID, value: 1700, canonicalKey: "turbine_speed"))

        let tc = policy.analyzeTorqueConverter(samples: samples)
        XCTAssertEqual(tc.toleranceSeconds, 4.5, accuracy: 1e-9)
        XCTAssertEqual(tc.sparseSampleCount, 2)
        XCTAssertEqual(tc.joinedPairCount, 1)
        XCTAssertEqual(tc.joinedSamples.first?.turbineSpeedRPM ?? -1, 1600, accuracy: 1e-9)
        XCTAssertTrue(tc.evidence.extractionConditions.contains { $0.contains("実採用結合許容窓: 4.50 秒") })
        XCTAssertTrue(tc.evidence.limitations.contains { $0.contains("実測中央サンプリング間隔") })
    }

    /// `engine_speed == 0` 時の速度比 `nil`（ゼロ除算防止）および非有限値・値域外除外を検証します。
    ///
    /// 責務: 0 rpm 時にスリップ回転差のみ算出し速度比を `nil` とすること、NaN/Inf/未デコード/値域外を除外することを確認します。
    func testPreventsZeroDivisionAndFiltersNonFiniteAndOutOfBoundsSamples() {
        let nanDateSample = SessionTelemetrySampleInput(
            sequence: 99,
            observedAt: Date(timeIntervalSinceReferenceDate: .nan),
            request: turbinePID,
            value: 1000,
            canonicalMetricKey: "turbine_speed"
        )
        let samples = [
            nanDateSample,
            makeSample(seq: 1, offset: 0, request: turbinePID, value: 800, canonicalKey: "turbine_speed"),
            makeSample(seq: 2, offset: 0, request: standardEngine, value: 0.0, canonicalKey: "engine_speed"),
            makeSample(seq: 3, offset: 10, request: turbinePID, value: 1500, canonicalKey: "turbine_speed"),
            makeSample(seq: 4, offset: 10, request: standardEngine, value: 2000.0, canonicalKey: "engine_speed"),
            makeSample(seq: 5, offset: 20, request: turbinePID, value: .nan, canonicalKey: "turbine_speed"),
            makeSample(seq: 6, offset: 30, request: turbinePID, value: .infinity, canonicalKey: "turbine_speed"),
            makeSample(seq: 7, offset: 40, request: turbinePID, value: 900, canonicalKey: "turbine_speed", isDecodable: false),
            makeSample(seq: 8, offset: 50, request: turbinePID, value: -10, canonicalKey: "turbine_speed", minVal: 0, maxVal: 9000),
            makeSample(seq: 9, offset: 60, request: turbinePID, value: 9500, canonicalKey: "turbine_speed", minVal: 0, maxVal: 9000)
        ]

        let tc = policy.analyzeTorqueConverter(samples: samples)
        XCTAssertEqual(tc.sparseSampleCount, 2)
        XCTAssertEqual(tc.joinedPairCount, 2)
        XCTAssertNil(tc.joinedSamples[0].speedRatio)
        XCTAssertEqual(tc.joinedSamples[0].slipRPM, -800.0, accuracy: 1e-9)
        XCTAssertEqual(tc.joinedSamples[1].speedRatio ?? -1, 0.75, accuracy: 1e-9)
        XCTAssertEqual(tc.joinedSamples[1].slipRPM, 500.0, accuracy: 1e-9)
        XCTAssertEqual(tc.speedRatioStatistics?.sampleCount, 1)
        XCTAssertEqual(tc.slipRPMStatistics?.sampleCount, 2)
    }

    /// ギア段・シフト位置・クラッチ/ロックアップ離散 0/1・ライン圧および巨大値ラベル安全化を検証します。
    ///
    /// 責務: 離散状態の集計・ON 立ち上がり回数・連続値統計が正しく算出され、Int 範囲外巨大値でクラッシュしないことを確認します。
    func testDiscreteAndContinuousObservationsAndHugeValueLabelSafety() {
        let hugeIntOverflow = Double(Int.max) * 2.0
        let gearValues: [Double] = [-0.0, 1.0, 2.0 + 1e-8, 3.556, hugeIntOverflow]
        var samples: [SessionTelemetrySampleInput] = gearValues.enumerated().map { idx, value in
            makeSample(seq: Int64(idx + 1), offset: Double(idx), request: gearPID, value: value, canonicalKey: "gear_position")
        }
        samples += [
            makeSample(seq: 10, offset: 0, request: shiftPID, value: 1.0, canonicalKey: "shift_position"),
            makeSample(seq: 11, offset: 1, request: shiftPID, value: 3.0, canonicalKey: "shift_position"),
            makeSample(seq: 12, offset: 2, request: shiftPID, value: 3.0, canonicalKey: "shift_position")
        ]
        let clutchValues = [0.0, 0.49, 0.5, 1.0, 0.2, 1.0, 0.0]
        samples += clutchValues.enumerated().map { idx, value in
            makeSample(seq: Int64(20 + idx), offset: Double(idx), request: clutchPID, value: value, canonicalKey: "clutch_switch")
        }
        samples += [
            makeSample(seq: 30, offset: 0, request: lockupPID, value: 1.0, canonicalKey: "lockup_clutch_state"),
            makeSample(seq: 31, offset: 1, request: lockupPID, value: 0.0, canonicalKey: "lockup_clutch_state"),
            makeSample(seq: 32, offset: 2, request: lockupPID, value: 1.0, canonicalKey: "lockup_clutch_state"),
            makeSample(seq: 40, offset: 0, request: linePressurePID, value: 350.0, canonicalKey: "line_pressure"),
            makeSample(seq: 41, offset: 2, request: linePressurePID, value: 420.0, canonicalKey: "line_pressure"),
            makeSample(seq: 42, offset: 1, request: linePressurePID, value: 500.0, canonicalKey: "line_pressure")
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertTrue(result.hasAnyObservation)
        XCTAssertNil(result.gearPosition?.onSampleCount)
        XCTAssertNil(result.gearPosition?.onTransitionCount)
        XCTAssertNil(result.gearPosition?.onRatio)
        XCTAssertEqual(result.gearPosition?.stateCounts.map(\.stateLabel), ["0", "1", "2", "3.56", hugeIntOverflow.description])

        XCTAssertEqual(result.shiftPosition?.stateCounts.count, 2)
        XCTAssertEqual(result.shiftPosition?.stateCounts.last?.ratio ?? -1, 2.0 / 3.0, accuracy: 1e-9)

        XCTAssertEqual(result.clutchSwitch?.onSampleCount, 3)
        XCTAssertEqual(result.clutchSwitch?.onTransitionCount, 2)
        XCTAssertEqual(result.clutchSwitch?.onRatio ?? -1, 3.0 / 7.0, accuracy: 1e-9)

        XCTAssertEqual(result.lockupClutchState?.onSampleCount, 2)
        XCTAssertEqual(result.lockupClutchState?.onTransitionCount, 2)

        XCTAssertEqual(result.linePressure?.statistics.minimum ?? -1, 350.0, accuracy: 1e-9)
        XCTAssertEqual(result.linePressure?.statistics.maximum ?? -1, 500.0, accuracy: 1e-9)
        XCTAssertEqual(result.linePressure?.statistics.latestValue ?? -1, 420.0, accuracy: 1e-9)
        XCTAssertEqual(result.linePressure?.unit, "kPa")
    }

    /// `.experimental` / `.localCustom` / `isDeprecated` 除外・空白キー補完・メタデータ優先順を検証します。
    ///
    /// 責務: P0 非採用条件の完全除外と、空白文字キーから定義へのフォールバックおよび単位/表示名解決を確認します。
    func testExcludesExperimentalLocalCustomDeprecatedAndResolvesBlankKeys() {
        let deprecatedGearPID = OBDPIDRequest(service: 0x22, pid: 0x10A1, header: 0x7A3)
        let expDefPID = OBDPIDRequest(service: 0x22, pid: 0x10A2, header: 0x7A3)
        let customDefPID = OBDPIDRequest(service: 0x22, pid: 0x10A3, header: 0x7A3)
        let defs: [OBDPIDRequest: OBDPIDDefinition] = [
            deprecatedGearPID: makeDef(request: deprecatedGearPID, canonicalKey: "gear_position", isDeprecated: true),
            expDefPID: makeDef(request: expDefPID, canonicalKey: "gear_position", status: .experimental),
            customDefPID: makeDef(request: customDefPID, canonicalKey: "gear_position", origin: .localCustom),
            gearPID: makeDef(
                request: gearPID,
                canonicalKey: "  gear_position  ",
                nameKey: "def.gear.name",
                unit: "def_unit",
                minVal: 0,
                maxVal: 8,
                revision: 5
            ),
            linePressurePID: makeDef(request: linePressurePID, canonicalKey: "line_pressure", nameKey: "  ", unit: "  ")
        ]
        let samples = [
            makeSample(seq: 1, offset: 0, request: gearPID, value: 3, canonicalKey: "  ", nameKey: "sample.gear", status: .experimental),
            makeSample(seq: 2, offset: 1, request: gearPID, value: 4, canonicalKey: "gear_position", origin: .localCustom),
            makeSample(seq: 3, offset: 2, request: deprecatedGearPID, value: 5, canonicalKey: "gear_position"),
            makeSample(seq: 4, offset: 3, request: expDefPID, value: 6, canonicalKey: "gear_position"),
            makeSample(seq: 5, offset: 4, request: customDefPID, value: 7, canonicalKey: "gear_position"),
            makeSample(seq: 6, offset: 5, request: gearPID, value: 9, canonicalKey: "gear_position"),
            makeSample(seq: 7, offset: 6, request: gearPID, value: 2, canonicalKey: " \n ", nameKey: "sample.gear", unit: "  "),
            makeSample(seq: 8, offset: 0, request: linePressurePID, value: 410, canonicalKey: "line_pressure", nameKey: " ", unit: " ")
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: defs)
        XCTAssertEqual(result.gearPosition?.statistics.sampleCount, 1)
        XCTAssertEqual(result.gearPosition?.statistics.latestValue ?? -1, 2.0, accuracy: 1e-9)
        XCTAssertEqual(result.gearPosition?.displayName, "def.gear.name")
        XCTAssertEqual(result.gearPosition?.unit, "def_unit")
        XCTAssertTrue(result.gearPosition?.evidence.extractionConditions.contains("定義リビジョン: rev.5") ?? false)

        XCTAssertEqual(result.linePressure?.displayName, "obd.pid.22.10F4.name")
        XCTAssertEqual(result.linePressure?.unit, "kPa")
    }

    /// 候補 PID 優先順位と全出力文字列の安全表現準拠（`SessionAnalysisSafetyValidator`）を検証します。
    ///
    /// 責務: 標準 PID 優先・件数優先・同一時刻 `sequence` 昇順整列および禁止表現非含有を確認します。
    func testCandidateRankingSequenceOrderAndSafetyValidatorCompliance() {
        let extendedEngine = OBDPIDRequest(service: 0x22, pid: 0x10C0, header: 0x7E0)
        let altLinePID = OBDPIDRequest(service: 0x22, pid: 0x10F5, header: 0x7A3)
        let samples = [
            makeSample(seq: 1, offset: 0, request: extendedEngine, value: 3000, canonicalKey: "engine_speed"),
            makeSample(seq: 2, offset: 0, request: standardEngine, value: 2000, canonicalKey: "engine_speed"),
            makeSample(seq: 3, offset: 0, request: turbinePID, value: 1500, canonicalKey: "turbine_speed"),
            makeSample(seq: 4, offset: 0, request: altLinePID, value: 300, canonicalKey: "line_pressure"),
            makeSample(seq: 5, offset: 0, request: linePressurePID, value: 400, canonicalKey: "line_pressure"),
            makeSample(seq: 10, offset: 1, request: linePressurePID, value: 450, canonicalKey: "line_pressure"),
            makeSample(seq: 8, offset: 1, request: linePressurePID, value: 410, canonicalKey: "line_pressure")
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertEqual(result.torqueConverter?.joinedSamples.first?.engineSpeedRPM ?? -1, 2000, accuracy: 1e-9)
        XCTAssertEqual(result.linePressure?.request, linePressurePID)
        XCTAssertEqual(result.linePressure?.statistics.latestValue ?? -1, 450, accuracy: 1e-9)

        let validator = SessionAnalysisSafetyValidator()
        let evidences = [
            result.torqueConverter?.evidence,
            result.linePressure?.evidence
        ].compactMap { $0 }
        let allTexts = evidences.flatMap { evidence in
            evidence.extractionConditions + evidence.limitations + evidence.referenceThresholds.map(\.label)
        }
        XCTAssertFalse(allTexts.isEmpty)
        XCTAssertEqual(validator.validateAll(allTexts), .valid)
    }

    /// `analyze(sessions:)` と `analyzeTorqueConverter(sessions:)` のセッション跨ぎ誤結合防止・ギャップ非汚染・後方互換を検証します。
    ///
    /// 責務: 別セッションの近接サンプルがトルコン結合されず、セッション間大空白でも許容窓とサンプリング注記が汚染されないことを確認します。
    func testAnalyzeSessionsAndTorqueConverterSessionsPreventCrossSessionJoinAndGapPollution() throws {
        // セッション1は engine_speed のみ (t=0, 1)、セッション2は turbine_speed のみ (t=1.5) -> 0.5秒差でも跨ぎ結合しない
        let crossBlockedTC = policy.analyzeTorqueConverter(sessions: [
            [
                makeSample(seq: 1, offset: 0.0, request: standardEngine, value: 2_000, canonicalKey: "engine_speed"),
                makeSample(seq: 2, offset: 1.0, request: standardEngine, value: 2_200, canonicalKey: "engine_speed")
            ],
            [
                makeSample(seq: 3, offset: 1.5, request: turbinePID, value: 1_800, canonicalKey: "turbine_speed")
            ]
        ])
        XCTAssertEqual(crossBlockedTC.sparseSampleCount, 1)
        XCTAssertEqual(crossBlockedTC.joinedPairCount, 0)
        XCTAssertTrue(crossBlockedTC.joinedSamples.isEmpty)

        let session1 = [
            makeSample(seq: 1, offset: 0.0, request: standardEngine, value: 2_000, canonicalKey: "engine_speed"),
            makeSample(seq: 2, offset: 1.0, request: standardEngine, value: 2_200, canonicalKey: "engine_speed"),
            makeSample(seq: 3, offset: 0.1, request: turbinePID, value: 1_600, canonicalKey: "turbine_speed"),
            makeSample(seq: 4, offset: 0.0, request: linePressurePID, value: 600, canonicalKey: "line_pressure"),
            makeSample(seq: 5, offset: 1.0, request: linePressurePID, value: 620, canonicalKey: "line_pressure")
        ]
        let session2 = [
            makeSample(seq: 6, offset: 10_800.0, request: standardEngine, value: 2_400, canonicalKey: "engine_speed"),
            makeSample(seq: 7, offset: 10_801.0, request: standardEngine, value: 2_500, canonicalKey: "engine_speed"),
            makeSample(seq: 8, offset: 10_800.2, request: turbinePID, value: 2_100, canonicalKey: "turbine_speed"),
            makeSample(seq: 9, offset: 10_800.0, request: linePressurePID, value: 700, canonicalKey: "line_pressure"),
            makeSample(seq: 10, offset: 10_801.0, request: linePressurePID, value: 720, canonicalKey: "line_pressure")
        ]

        XCTAssertFalse(policy.analyze(sessions: []).hasAnyObservation)
        let multi = policy.analyze(sessions: [session1, session2])
        let tc = try XCTUnwrap(multi.torqueConverter)
        XCTAssertEqual(tc.joinedPairCount, 2)
        XCTAssertEqual(tc.toleranceSeconds, 2.5, accuracy: 1e-9)
        XCTAssertTrue(tc.evidence.limitations.contains { $0.contains("約 1.0 秒") })

        let line = try XCTUnwrap(multi.linePressure)
        XCTAssertEqual(line.statistics.sampleCount, 4)
        XCTAssertTrue(line.evidence.limitations.contains { $0.contains("約 1.0 秒") })
        XCTAssertEqual(policy.analyze(samples: session1), policy.analyze(sessions: [session1]))
        XCTAssertEqual(
            policy.analyzeTorqueConverter(samples: session1),
            policy.analyzeTorqueConverter(sessions: [session1])
        )
    }
}
