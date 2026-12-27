import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisExtendedHealthSignalEvaluator` の全 5 系統早期不調兆候評価・境界値・単位正規化・非有限値防御・上限クランプを検証します。
final class AnalysisExtendedHealthSignalEvaluatorTests: XCTestCase {
    private let dummyEvidence = CalculationEvidenceDescriptor(
        title: "test.evidence",
        formulaExpression: "test",
        sampleCount: 1
    )

    /// `attentionHighlightKey(for:)` が全 5 系統で定義済みの attention キーを返すことを検証します。
    ///
    /// 責務: 系統種別とハブカード注目要約ローカライズキーの写像が完全であることを確認します。
    func testAttentionHighlightKeysForAllFiveSystems() {
        let expected: [(AnalysisHubSystemKind, String)] = [
            (.engine, "analysis.hub.system.engine.highlight.attention"),
            (.thermalManagement, "analysis.hub.system.thermal.highlight.attention"),
            (.drivetrain, "analysis.hub.system.drivetrain.highlight.attention"),
            (.drivingBehavior, "analysis.hub.system.driving.highlight.attention"),
            (.electrical, "analysis.hub.system.electrical.highlight.attention")
        ]
        for (kind, key) in expected {
            XCTAssertEqual(AnalysisExtendedHealthSignalEvaluator.attentionHighlightKey(for: kind), key)
        }
    }

    /// 空スナップショット時に全 5 系統が `Signal.none` を返すことを検証します。
    ///
    /// 責務: 拡張データ未観測時に注目件数 0・減点量 0.0 となることを確認します。
    func testEvaluateEmptySnapshotReturnsNoneForAllSystems() {
        for system in AnalysisHubSystemKind.allCases {
            let signal = AnalysisExtendedHealthSignalEvaluator.evaluate(
                system: system,
                extendedSnapshot: .empty
            )
            XCTAssertEqual(signal, .none)
        }
    }

    /// エンジン系統（失火・ラフネス偏り・ノック・VVT 偏差）の境界値と上限 40.0 クランプを検証します。
    ///
    /// 責務: 4 トリガーそれぞれの閾値未満非検知・閾値以上検知および複合減点（54.0 -> 40.0）を確認します。
    func testEngineSignalBoundariesAndPenaltyClamp() {
        let justBelow = makeSnapshot(
            vvt: makeVVTResult(intakeDeviationP95: 4.99, knockRetardP95: 1.99, knockRetardMin: -2.99, knockRetardMax: 2.99, knockCorrectionMin: -1.99),
            roughness: makeRoughnessResult(occurredCylinders: [], medianRange: 2.99, peakValue: 9.99)
        )
        XCTAssertEqual(evaluate(.engine, justBelow), .none)

        // 1. 失火発生 -> +1, +20.0
        XCTAssertEqual(
            evaluate(.engine, makeSnapshot(roughness: makeRoughnessResult(occurredCylinders: [.cylinder1]))),
            .init(attentionCount: 1, scorePenalty: 20.0)
        )
        // 2. ラフネス偏り（中央値レンジ 3.0 / ピーク 10.0）-> +1, +12.0
        for r in [makeRoughnessResult(medianRange: 3.0), makeRoughnessResult(peakValue: 10.0)] {
            XCTAssertEqual(evaluate(.engine, makeSnapshot(roughness: r)), .init(attentionCount: 1, scorePenalty: 12.0))
        }
        // 3. ノック遅角（p95 / min / max 絶対値）およびノック補正（min <= -2.0）-> +1, +12.0
        for v in [
            makeVVTResult(knockRetardP95: -2.0), makeVVTResult(knockRetardMin: -3.0),
            makeVVTResult(knockRetardMax: 3.0), makeVVTResult(knockCorrectionMin: -2.0)
        ] {
            XCTAssertEqual(evaluate(.engine, makeSnapshot(vvt: v)), .init(attentionCount: 1, scorePenalty: 12.0))
        }
        // 4. VVT 偏差（p95 >= 5.0）-> +1, +10.0
        XCTAssertEqual(
            evaluate(.engine, makeSnapshot(vvt: makeVVTResult(intakeDeviationP95: 5.0))),
            .init(attentionCount: 1, scorePenalty: 10.0)
        )

        // 全 4 項目発火時（20 + 12 + 12 + 10 = 54）-> 40.0 クランプ
        let allTriggered = makeSnapshot(
            vvt: makeVVTResult(intakeDeviationP95: 5.0, knockRetardP95: 2.0),
            roughness: makeRoughnessResult(occurredCylinders: [.cylinder2], medianRange: 3.0)
        )
        XCTAssertEqual(evaluate(.engine, allTriggered), .init(attentionCount: 4, scorePenalty: 40.0))
    }

    /// 熱マネジメント系統（触媒・MT/デフ油温・IC 出口・DPF・ファン）の境界値と上限クランプを検証します。
    ///
    /// 責務: 5 指標それぞれの閾値未満非検知・閾値以上検知および複合減点（63.0 -> 40.0）を確認します。
    func testThermalSignalBoundariesAndPenaltyClamp() {
        let justBelow = makeSnapshot(thermal: makeThermalResult(
            catalystP95: 899.9, catalystMax: 949.9,
            mtDiffP95: 114.9, mtDiffMax: 124.9,
            intercoolerP95: 64.9, dpfP95: 649.9, fanMedian: 79.9
        ))
        XCTAssertEqual(evaluate(.thermalManagement, justBelow), .none)

        let cases: [(ThermalExtendedDiagnosticsPolicy.Result, Double)] = [
            (makeThermalResult(catalystP95: 900.0), 15.0),
            (makeThermalResult(catalystMax: 950.0), 15.0),
            (makeThermalResult(mtDiffP95: 115.0), 15.0),
            (makeThermalResult(mtDiffMax: 125.0), 15.0),
            (makeThermalResult(intercoolerP95: 65.0), 8.0),
            (makeThermalResult(dpfP95: 650.0), 15.0),
            (makeThermalResult(fanMedian: 80.0), 10.0)
        ]
        for (thermal, expectedPenalty) in cases {
            XCTAssertEqual(
                evaluate(.thermalManagement, makeSnapshot(thermal: thermal)),
                .init(attentionCount: 1, scorePenalty: expectedPenalty)
            )
        }

        let allTriggered = makeSnapshot(thermal: makeThermalResult(
            catalystP95: 900.0, mtDiffP95: 115.0, intercoolerP95: 65.0, dpfP95: 650.0, fanMedian: 80.0
        ))
        XCTAssertEqual(evaluate(.thermalManagement, allTriggered), .init(attentionCount: 5, scorePenalty: 40.0))
    }

    /// 駆動・ミッション系統（トルコン・ライン圧 kPa/MPa/bar 単位正規化）の境界値とサンプル数下限を検証します。
    ///
    /// 責務: `joinedPairCount >= 5` / `sampleCount >= 5` ガードおよび `kPa <= 100.0` / `MPa <= 0.1` / `bar <= 1.0` の単位変換を確認します。
    func testDrivetrainSignalBoundariesSampleFloorsAndLinePressureUnits() {
        let insufficientSamples = makeSnapshot(drivetrain: makeDrivetrainResult(
            tcJoinedCount: 4, tcSlipP95: 700.0, tcRatioMedian: 0.5,
            lineCount: 4, lineMin: 50.0, lineUnit: "kPa"
        ))
        XCTAssertEqual(evaluate(.drivetrain, insufficientSamples), .none)

        let justBelow = makeSnapshot(drivetrain: makeDrivetrainResult(
            tcJoinedCount: 5, tcSlipP95: 599.9, tcRatioMedian: 0.75,
            lineCount: 5, lineMin: 100.1, lineUnit: "kPa"
        ))
        XCTAssertEqual(evaluate(.drivetrain, justBelow), .none)

        let nonTriggered: [DrivetrainExtendedDiagnosticsResult] = [
            makeDrivetrainResult(lineCount: 5, lineMin: 0.101, lineUnit: "MPa"),
            makeDrivetrainResult(lineCount: 5, lineMin: 1.01, lineUnit: "bar")
        ]
        for dt in nonTriggered {
            XCTAssertEqual(evaluate(.drivetrain, makeSnapshot(drivetrain: dt)), .none)
        }
        let triggered: [DrivetrainExtendedDiagnosticsResult] = [
            makeDrivetrainResult(tcJoinedCount: 5, tcSlipP95: 600.0, tcRatioMedian: 0.8),
            makeDrivetrainResult(tcJoinedCount: 5, tcSlipP95: 100.0, tcRatioMedian: 0.749),
            makeDrivetrainResult(lineCount: 5, lineMin: 100.0, lineUnit: "kPa"),
            makeDrivetrainResult(lineCount: 5, lineMin: 0.1, lineUnit: " MPa "),
            makeDrivetrainResult(lineCount: 5, lineMin: 1.0, lineUnit: "bar")
        ]
        for dt in triggered {
            XCTAssertEqual(evaluate(.drivetrain, makeSnapshot(drivetrain: dt)), .init(attentionCount: 1, scorePenalty: 15.0))
        }

        let bothTriggered = makeSnapshot(drivetrain: makeDrivetrainResult(
            tcJoinedCount: 5, tcSlipP95: 600.0, tcRatioMedian: 0.7,
            lineCount: 5, lineMin: 80.0, lineUnit: "kPa"
        ))
        XCTAssertEqual(evaluate(.drivetrain, bothTriggered), .init(attentionCount: 2, scorePenalty: 30.0))
    }

    /// 走行・ドライビング系統（車輪速差・ブレーキ固着・舵角ズレ）の境界値とサンプル数下限を検証します。
    ///
    /// 責務: 3 指標のサンプル数不足時非検知・閾値境界・複合減点（37.0）を確認します。
    func testDrivingSignalBoundariesAndSampleFloors() {
        let insufficientSamples = makeSnapshot(driving: makeDrivingResult(
            lrDiffP95: 3.99, frDiffP95: 4.99,
            brakeCount: 9, brakeOnRatio: 0.95,
            steeringCount: 19, steeringMedian: 20.0
        ))
        XCTAssertEqual(evaluate(.drivingBehavior, insufficientSamples), .none)

        let justBelow = makeSnapshot(driving: makeDrivingResult(
            lrDiffP95: 3.99, frDiffP95: 4.99,
            brakeCount: 10, brakeOnRatio: 0.849,
            steeringCount: 20, steeringMedian: -14.99
        ))
        XCTAssertEqual(evaluate(.drivingBehavior, justBelow), .none)

        let cases: [(DrivingChassisDynamicsResult, Double)] = [
            (makeDrivingResult(lrDiffP95: 4.0), 15.0),
            (makeDrivingResult(frDiffP95: 5.0), 15.0),
            (makeDrivingResult(brakeCount: 10, brakeOnRatio: 0.85), 12.0),
            (makeDrivingResult(steeringCount: 20, steeringMedian: -15.0), 10.0)
        ]
        for (driving, penalty) in cases {
            XCTAssertEqual(
                evaluate(.drivingBehavior, makeSnapshot(driving: driving)),
                .init(attentionCount: 1, scorePenalty: penalty)
            )
        }

        let allTriggered = makeSnapshot(driving: makeDrivingResult(
            lrDiffP95: 4.0, brakeCount: 10, brakeOnRatio: 0.85, steeringCount: 20, steeringMedian: 15.0
        ))
        XCTAssertEqual(evaluate(.drivingBehavior, allTriggered), .init(attentionCount: 3, scorePenalty: 37.0))
    }

    /// 電装・ヘルス系統（SOC・バッテリー温度・オルタデューティ・放電電流）の境界値とクランプを検証します。
    ///
    /// 責務: 4 指標の境界値・サンプル数下限（電流 `>= 10`）・複合減点（51.0 -> 40.0）を確認します。
    func testElectricalSignalBoundariesSampleFloorAndPenaltyClamp() {
        let justBelow = makeSnapshot(electrical: makeElectricalResult(
            socMin: 50.1, socMedian: 60.1, tempP95: 49.9, altMedian: 84.9,
            currentCount: 10, currentMedian: -9.99
        ))
        XCTAssertEqual(evaluate(.electrical, justBelow), .none)

        let insufficientCurrent = makeSnapshot(electrical: makeElectricalResult(
            currentCount: 9, currentMedian: -15.0
        ))
        XCTAssertEqual(evaluate(.electrical, insufficientCurrent), .none)

        let cases: [(ElectricalExtendedDiagnosticsResult, Double)] = [
            (makeElectricalResult(socMin: 50.0, socMedian: 70.0), 15.0),
            (makeElectricalResult(socMin: 55.0, socMedian: 60.0), 15.0),
            (makeElectricalResult(tempP95: 50.0), 12.0),
            (makeElectricalResult(altMedian: 85.0), 12.0),
            (makeElectricalResult(currentCount: 10, currentMedian: -10.0), 12.0)
        ]
        for (electrical, penalty) in cases {
            XCTAssertEqual(
                evaluate(.electrical, makeSnapshot(electrical: electrical)),
                .init(attentionCount: 1, scorePenalty: penalty)
            )
        }

        let allTriggered = makeSnapshot(electrical: makeElectricalResult(
            socMin: 40.0, socMedian: 55.0, tempP95: 55.0, altMedian: 90.0, currentCount: 10, currentMedian: -12.0
        ))
        XCTAssertEqual(evaluate(.electrical, allTriggered), .init(attentionCount: 4, scorePenalty: 40.0))
    }

    /// 非有限値（`NaN` / `Infinity` / `-Infinity`）混入時に誤検知しないことを検証します。
    ///
    /// 責務: すべての有限性ヘルパー分岐で非有限値が安全に無視され、`Signal.none` となることを確認します。
    func testNonFiniteValuesNeverTriggerFalsePositives() {
        let nonFiniteSnapshot = makeSnapshot(
            vvt: makeVVTResult(
                intakeDeviationP95: .nan,
                knockRetardP95: .infinity,
                knockRetardMin: -.infinity,
                knockRetardMax: .nan,
                knockCorrectionMin: -.infinity
            ),
            roughness: makeRoughnessResult(medianRange: .infinity, peakValue: .nan),
            thermal: makeThermalResult(
                catalystP95: .nan, catalystMax: .infinity,
                mtDiffP95: .infinity, mtDiffMax: .nan,
                intercoolerP95: .infinity, dpfP95: .nan, fanMedian: .infinity
            ),
            drivetrain: makeDrivetrainResult(
                tcJoinedCount: 10, tcSlipP95: .infinity, tcRatioMedian: -.infinity,
                lineCount: 10, lineMin: -.infinity, lineUnit: "kPa"
            ),
            driving: makeDrivingResult(
                lrDiffP95: .nan, frDiffP95: .infinity,
                brakeCount: 15, brakeOnRatio: .nan,
                steeringCount: 25, steeringMedian: -.infinity
            ),
            electrical: makeElectricalResult(
                socMin: -.infinity, socMedian: .nan,
                tempP95: .infinity, altMedian: .nan,
                currentCount: 15, currentMedian: -.infinity
            )
        )

        for system in AnalysisHubSystemKind.allCases {
            XCTAssertEqual(evaluate(system, nonFiniteSnapshot), .none)
        }
    }

    // MARK: - Fixture Builders

    /// 評価呼び出しの記述を簡潔にするヘルパーです。
    ///
    /// 責務: 対象系統とスナップショットから `evaluate(system:extendedSnapshot:)` を呼び出します。
    private func evaluate(
        _ system: AnalysisHubSystemKind,
        _ snapshot: AnalysisWorkspaceExtendedSnapshot
    ) -> AnalysisExtendedHealthSignalEvaluator.Signal {
        AnalysisExtendedHealthSignalEvaluator.evaluate(system: system, extendedSnapshot: snapshot)
    }

    /// 任意系統のみを差し替えた `AnalysisWorkspaceExtendedSnapshot` を構築します。
    ///
    /// 責務: 未指定系統を `.empty` として単一/複合系統テスト用のスナップショットを生成します。
    private func makeSnapshot(
        vvt: EngineVVTAndKnockDiagnosticsPolicy.Result? = nil,
        roughness: EngineCylinderRoughnessDiagnosticsPolicy.Result? = nil,
        thermal: ThermalExtendedDiagnosticsPolicy.Result? = nil,
        drivetrain: DrivetrainExtendedDiagnosticsResult? = nil,
        driving: DrivingChassisDynamicsResult? = nil,
        electrical: ElectricalExtendedDiagnosticsResult? = nil
    ) -> AnalysisWorkspaceExtendedSnapshot {
        let base = AnalysisWorkspaceExtendedSnapshot.empty
        return AnalysisWorkspaceExtendedSnapshot(
            engineVVTAndKnock: vvt ?? base.engineVVTAndKnock,
            engineCylinderRoughness: roughness ?? base.engineCylinderRoughness,
            engineFuelTorque: base.engineFuelTorque,
            thermalExtended: thermal ?? base.thermalExtended,
            drivetrainExtended: drivetrain ?? base.drivetrainExtended,
            drivingChassisDynamics: driving ?? base.drivingChassisDynamics,
            electricalExtended: electrical ?? base.electricalExtended,
            dynamicMetricsByCategory: [:]
        )
    }

    /// VVT・ノック診断結果を構築します。
    ///
    /// 責務: 指定された偏差 p95・ノック遅角・ノック補正統計を持つテスト用結果を返します。
    private func makeVVTResult(
        intakeDeviationP95: Double? = nil,
        knockRetardP95: Double? = nil,
        knockRetardMin: Double? = nil,
        knockRetardMax: Double? = nil,
        knockCorrectionMin: Double? = nil
    ) -> EngineVVTAndKnockDiagnosticsPolicy.Result {
        let deviation = intakeDeviationP95.map {
            EngineVVTAndKnockDiagnosticsPolicy.VVTDeviationSummary(
                pairedSampleCount: 10, meanSignedDeviationDegrees: $0,
                meanAbsoluteDeviationDegrees: abs($0), p95AbsoluteDeviationDegrees: $0,
                maximumAbsoluteDeviationDegrees: abs($0), joinToleranceSeconds: 2.5, evidence: dummyEvidence
            )
        }
        let retardObs = (knockRetardP95 != nil || knockRetardMin != nil || knockRetardMax != nil).then {
            EngineVVTAndKnockDiagnosticsPolicy.KnockMetricObservation(
                canonicalMetricKey: .knockRetard,
                summary: EngineVVTAndKnockDiagnosticsPolicy.MetricSummary(
                    sampleCount: 5, minimum: knockRetardMin ?? 0, median: 0, p95: knockRetardP95 ?? 0,
                    maximum: knockRetardMax ?? 0, latestValue: 0, unit: "°", medianGapSeconds: 1.0,
                    definitionRevision: 1, originKind: .officialAdmin, evidence: dummyEvidence
                ),
                nonZeroSampleCount: 1
            )
        }
        let correctionObs = knockCorrectionMin.map { minVal in
            EngineVVTAndKnockDiagnosticsPolicy.KnockMetricObservation(
                canonicalMetricKey: .knockCorrection,
                summary: EngineVVTAndKnockDiagnosticsPolicy.MetricSummary(
                    sampleCount: 5, minimum: minVal, median: 0, p95: 0, maximum: 0, latestValue: minVal,
                    unit: "°", medianGapSeconds: 1.0, definitionRevision: 1, originKind: .officialAdmin,
                    evidence: dummyEvidence
                ),
                nonZeroSampleCount: 1
            )
        }
        let base = AnalysisWorkspaceExtendedSnapshot.empty.engineVVTAndKnock
        return .init(
            intakeBank1: .init(channel: .intakeBank1, actual: nil, target: nil, deviation: deviation),
            exhaustBank1: base.exhaustBank1,
            intakeBank2: base.intakeBank2,
            exhaustBank2: base.exhaustBank2,
            knock: .init(correction: correctionObs, retard: retardObs),
            excludedUnverifiedOrLocalCount: 0
        )
    }

    /// 気筒別ラフネス・失火診断結果を構築します。
    ///
    /// 責務: 失火発生気筒とラフネス偏り/ピーク値を持つテスト用結果を返します。
    private func makeRoughnessResult(
        occurredCylinders: [EngineCylinderRoughnessDiagnosticsPolicy.CylinderNumber] = [],
        medianRange: Double? = nil, peakValue: Double? = nil
    ) -> EngineCylinderRoughnessDiagnosticsPolicy.Result {
        .init(
            roughness: .init(
                cylinders: [], peakCylinder: peakValue != nil ? .cylinder1 : nil, peakValue: peakValue,
                interCylinderMedianRange: medianRange, interCylinderMaximumRange: nil, interCylinderLatestRange: nil, evidence: nil
            ),
            misfire: .init(
                cylinders: [], totalSessionIncrement: occurredCylinders.isEmpty ? nil : 1.0,
                incrementedCylinders: occurredCylinders, occurredCylinders: occurredCylinders, evidence: nil
            ),
            excludedUnverifiedOrLocalCount: 0
        )
    }

    /// 熱マネジメント拡張診断結果を構築します。
    ///
    /// 責務: 指定した熱指標の p95/max/median を持つ `ThermalExtendedDiagnosticsPolicy.Result` を返します。
    private func makeThermalResult(
        catalystP95: Double? = nil, catalystMax: Double? = nil, mtDiffP95: Double? = nil, mtDiffMax: Double? = nil,
        intercoolerP95: Double? = nil, dpfP95: Double? = nil, fanMedian: Double? = nil
    ) -> ThermalExtendedDiagnosticsPolicy.Result {
        func makeObs(
            _ kind: ThermalExtendedDiagnosticsPolicy.MetricKind, p95: Double = 0, max: Double = 0, median: Double = 0
        ) -> ThermalExtendedDiagnosticsPolicy.MetricObservation {
            .init(
                kind: kind, canonicalMetricKey: kind.canonicalMetricKey, titleKey: kind.titleKey,
                unit: kind.expectedUnit, sampleCount: 5, minValue: 0, medianValue: median,
                p95Value: p95, maxValue: max, latestValue: max, medianGapSeconds: 1.0, samplingNote: nil, evidence: dummyEvidence
            )
        }
        return .init(
            analyzedSessionCount: 1,
            catalystTemperatureB1S1: (catalystP95 != nil || catalystMax != nil)
                ? makeObs(.catalystTemperatureB1S1, p95: catalystP95 ?? 0, max: catalystMax ?? 0) : nil,
            mtDifferentialOilTemperature: (mtDiffP95 != nil || mtDiffMax != nil)
                ? makeObs(.mtDifferentialOilTemperature, p95: mtDiffP95 ?? 0, max: mtDiffMax ?? 0) : nil,
            intercoolerOutletTemperature: intercoolerP95.map { makeObs(.intercoolerOutletTemperature, p95: $0) },
            dieselParticulateFilterTemperature: dpfP95.map { makeObs(.dieselParticulateFilterTemperature, p95: $0) },
            coolingFanDuty: fanMedian.map { makeObs(.coolingFanDuty, median: $0) }
        )
    }

    /// 駆動・ミッション拡張診断結果を構築します。
    ///
    /// 責務: トルコン結合件数・スリップ/速度比・ライン圧件数/最小値/単位を持つテスト用結果を返します。
    private func makeDrivetrainResult(
        tcJoinedCount: Int? = nil, tcSlipP95: Double? = nil, tcRatioMedian: Double? = nil,
        lineCount: Int? = nil, lineMin: Double? = nil, lineUnit: String = "kPa"
    ) -> DrivetrainExtendedDiagnosticsResult {
        let tc = tcJoinedCount.map { count in
            DrivetrainExtendedDiagnosticsResult.TorqueConverterAnalysis(
                sparseSampleCount: count, joinedPairCount: count, toleranceSeconds: 2.5, joinedSamples: [],
                speedRatioStatistics: tcRatioMedian.map { makeStats(median: $0, sampleCount: count) },
                slipRPMStatistics: tcSlipP95.map { makeStats(p95: $0, sampleCount: count) }, evidence: dummyEvidence
            )
        }
        let line = lineCount.map { count in
            DrivetrainExtendedDiagnosticsResult.ContinuousMetricObservation(
                canonicalMetricKey: .linePressure, request: OBDPIDRequest(service: 0x22, pid: 0x1035, header: 0x7A3),
                displayName: "line_pressure", unit: lineUnit,
                statistics: makeStats(minimum: lineMin ?? 500.0, sampleCount: count), evidence: dummyEvidence
            )
        }
        return .init(torqueConverter: tc, gearPosition: nil, shiftPosition: nil, clutchSwitch: nil, lockupClutchState: nil, linePressure: line)
    }

    /// 走行・シャシー拡張診断結果を構築します。
    ///
    /// 責務: 車輪速差・ブレーキスイッチ・舵角指標を持つテスト用結果を返します。
    private func makeDrivingResult(
        lrDiffP95: Double? = nil, frDiffP95: Double? = nil,
        brakeCount: Int? = nil, brakeOnRatio: Double? = nil,
        steeringCount: Int? = nil, steeringMedian: Double? = nil
    ) -> DrivingChassisDynamicsResult {
        func makeMetric(_ p95: Double = 0, median: Double = 0, count: Int = 5) -> DrivingChassisDynamicsResult.MetricSummary {
            .init(
                unit: "unit", sampleCount: count, minValue: 0, medianValue: median,
                p95Value: p95, maxValue: p95, latestValue: median, evidence: dummyEvidence
            )
        }
        let wheelSpeeds = (lrDiffP95 != nil || frDiffP95 != nil) ? DrivingChassisDynamicsResult.WheelSpeedsSummary(
            frontLeft: nil, frontRight: nil, rearLeft: nil, rearRight: nil,
            leftRightDifference: lrDiffP95.map { makeMetric($0) },
            frontRearDifference: frDiffP95.map { makeMetric($0) }
        ) : nil
        let brake = brakeCount.map { count in
            DrivingChassisDynamicsResult.BrakeSwitchSummary(
                sampleCount: count, onSampleCount: count, onEventCount: 1, onSampleRatio: brakeOnRatio ?? 0,
                onTotalSeconds: 1, totalObservedSeconds: 2, medianGapSeconds: 0.1, evidence: dummyEvidence
            )
        }
        let steering = steeringCount.map { count in
            DrivingChassisDynamicsResult.SteeringSummary(
                statistics: makeMetric(0, median: steeringMedian ?? 0, count: count),
                maxLeftAngleDegrees: nil, maxRightAngleDegrees: nil, maxAbsoluteAngleDegrees: abs(steeringMedian ?? 0)
            )
        }
        return .init(
            analyzedSessionCount: 1, steeringAngle: steering, brakeSwitch: brake, brakePressure: nil,
            wheelSpeeds: wheelSpeeds, lateralAcceleration: nil, longitudinalAcceleration: nil, yawRate: nil
        )
    }

    /// 電装・ヘルス拡張診断結果を構築します。
    ///
    /// 責務: SOC・バッテリー温度・オルタネーター・バッテリー電流指標を持つテスト用結果を返します。
    private func makeElectricalResult(
        socMin: Double? = nil, socMedian: Double? = nil, tempP95: Double? = nil,
        altMedian: Double? = nil, currentCount: Int? = nil, currentMedian: Double? = nil
    ) -> ElectricalExtendedDiagnosticsResult {
        func makeSummary(_ key: CanonicalMetricKey, _ stats: TelemetryMetricStatistics) -> ElectricalExtendedDiagnosticsResult.MetricSummary {
            .init(
                canonicalMetricKey: key, unit: CanonicalMetricCatalog.descriptor(for: key).expectedUnit,
                statistics: stats, medianGapSeconds: 1.0, samplingNote: nil, usedPIDs: [], evidence: dummyEvidence
            )
        }
        return .init(
            batteryCurrent: currentCount.map { makeSummary(.batteryCurrent, makeStats(median: currentMedian ?? 0, sampleCount: $0)) },
            batteryTemperature: tempP95.map { makeSummary(.batteryTemperature, makeStats(p95: $0, sampleCount: 5)) },
            batterySOC: (socMin != nil || socMedian != nil)
                ? makeSummary(.batterySOC, makeStats(median: socMedian ?? 80, minimum: socMin ?? 80, sampleCount: 5)) : nil,
            alternatorDuty: altMedian.map { makeSummary(.alternatorDuty, makeStats(median: $0, sampleCount: 5)) },
            odometer: nil, excludedUnverifiedOrLocalCustomCount: 0, excludedOutOfRangeOrNonFiniteCount: 0
        )
    }

    /// 指定値入りの `TelemetryMetricStatistics` を生成します。
    ///
    /// 責務: 境界テスト用の `median` / `p95` / `minimum` / `sampleCount` を簡潔に構築します。
    private func makeStats(median: Double = 0, p95: Double = 0, minimum: Double = 0, sampleCount: Int = 5) -> TelemetryMetricStatistics {
        .init(
            median: median, p95: p95, minimum: minimum, maximum: max(median, p95),
            iqr: 0, mad: 0, sampleCount: sampleCount, excludedOutOfRangeCount: 0, latestValue: median
        )
    }
}

private extension Bool {
    /// 真値時のみクロージャを実行して値を返す補助メソッドです。
    func then<T>(_ body: () -> T) -> T? { self ? body() : nil }
}
