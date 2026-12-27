import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceExtendedSnapshotBuilder` の 5 系統拡張組立・P0 境界・#14 除外・件数算出・ハブ統合を検証します。
final class AnalysisWorkspaceExtendedSnapshotBuilderTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_760_100_000)

    /// 空セッション入力時に全 5 系統 Tier 1/Tier 2 が空かつ拡張サンプル件数が全系統 0 となることを検証します。
    ///
    /// 責務: データ 0 件防御と `Output.extendedSampleCount(for:)` の未登録フォールバック `0` を確認します。
    func testBuildWithEmptySessionsReturnsEmptyResultsAndZeroCounts() {
        let output = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [],
            resolvedDefinitions: [:]
        )

        XCTAssertFalse(output.extendedSnapshot.engineVVTAndKnock.hasAnyObservedData)
        XCTAssertFalse(output.extendedSnapshot.engineCylinderRoughness.hasAnyObservedData)
        XCTAssertFalse(output.extendedSnapshot.engineFuelTorque.hasAnyObservedData)
        XCTAssertTrue(output.extendedSnapshot.thermalExtended.isEmpty)
        XCTAssertEqual(output.extendedSnapshot.thermalExtended.analyzedSessionCount, 0)
        XCTAssertNil(output.extendedSnapshot.drivetrainExtended.torqueConverter)
        XCTAssertNil(output.extendedSnapshot.drivetrainExtended.gearPosition)
        XCTAssertEqual(output.extendedSnapshot.drivingChassisDynamics.analyzedSessionCount, 0)
        XCTAssertNil(output.extendedSnapshot.drivingChassisDynamics.steeringAngle)
        XCTAssertNil(output.extendedSnapshot.electricalExtended.odometer)
        XCTAssertNil(output.extendedSnapshot.electricalExtended.batteryCurrent)
        for category in OBDPIDCategory.allCases {
            XCTAssertTrue(output.extendedSnapshot.dynamicSummary(for: category).items.isEmpty)
        }
        for system in AnalysisHubSystemKind.allCases {
            XCTAssertEqual(output.extendedSampleCountsBySystem[system], 0)
            XCTAssertEqual(output.extendedSampleCount(for: system), 0)
        }

        let partialOutput = AnalysisWorkspaceExtendedSnapshotBuilder.Output(
            extendedSnapshot: .empty,
            extendedSampleCountsBySystem: [.engine: 7]
        )
        XCTAssertEqual(partialOutput.extendedSampleCount(for: .engine), 7)
        XCTAssertEqual(partialOutput.extendedSampleCount(for: .thermalManagement), 0)
    }

    /// 全 5 系統の Tier 1 拡張（Engine 3 種含む）と Tier 2 動的サマリーが重複なく組み立てられることを検証します。
    ///
    /// 責務: 5 系統すべての Tier 1 指標・未重複 Tier 2 指標・`extendedSampleCountsBySystem` の正確な合算を確認します。
    func testBuildAssemblesAllFiveSystemsTier1AndTier2WithoutDoubleCounting() {
        let engineTier2Req = OBDPIDRequest(service: 0x22, pid: 0x11A1, header: 0x7E0)
        let drivingTier2Req = OBDPIDRequest(service: 0x22, pid: 0x11D1, header: 0x7B0)
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            engineTier2Req: makeDefinition(
                request: engineTier2Req,
                category: .engine,
                nameKey: "custom.engine.tier2",
                unit: "kPa"
            ),
            drivingTier2Req: makeDefinition(
                request: drivingTier2Req,
                category: .drivingBehavior,
                nameKey: "custom.driving.tier2",
                unit: "%"
            )
        ]
        let samples = makeEngineSamples(tier2Request: engineTier2Req)
            + makeThermalAndDrivetrainSamples()
            + makeDrivingAndElectricalSamples(tier2Request: drivingTier2Req)
        let session = makeCachedSession(samples: samples)

        let output = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [session],
            resolvedDefinitions: definitions
        )
        let ext = output.extendedSnapshot

        XCTAssertEqual(ext.engineVVTAndKnock.intakeBank1.deviation?.pairedSampleCount, 2)
        XCTAssertEqual(ext.engineVVTAndKnock.exhaustBank1.deviation?.pairedSampleCount, 1)
        XCTAssertEqual(ext.engineVVTAndKnock.intakeBank2.actual?.sampleCount, 1)
        XCTAssertEqual(ext.engineVVTAndKnock.exhaustBank2.actual?.sampleCount, 1)
        XCTAssertEqual(ext.engineVVTAndKnock.knock.correction?.summary.sampleCount, 1)
        XCTAssertEqual(ext.engineVVTAndKnock.knock.retard?.summary.sampleCount, 1)
        XCTAssertEqual(ext.engineCylinderRoughness.roughness.observation(for: .cylinder1)?.sampleCount, 2)
        XCTAssertEqual(ext.engineCylinderRoughness.misfire.observation(for: .cylinder1)?.sampleCount, 1)
        XCTAssertEqual(ext.engineFuelTorque.fuelRailPressureRelative?.sampleCount, 2)
        XCTAssertEqual(ext.engineFuelTorque.engineFuelRate?.sampleCount, 1)
        XCTAssertEqual(ext.thermalExtended.catalystTemperatureB1S1?.sampleCount, 2)
        XCTAssertEqual(ext.thermalExtended.coolingFanDuty?.sampleCount, 1)
        XCTAssertEqual(ext.drivetrainExtended.torqueConverter?.sparseSampleCount, 2)
        XCTAssertEqual(ext.drivetrainExtended.gearPosition?.statistics.sampleCount, 2)
        XCTAssertEqual(ext.drivetrainExtended.linePressure?.statistics.sampleCount, 2)
        XCTAssertEqual(ext.drivingChassisDynamics.steeringAngle?.sampleCount, 2)
        XCTAssertEqual(ext.drivingChassisDynamics.wheelSpeeds?.frontLeft?.sampleCount, 1)
        XCTAssertEqual(ext.drivingChassisDynamics.yawRate?.sampleCount, 1)
        XCTAssertEqual(ext.electricalExtended.batteryCurrent?.statistics.sampleCount, 2)
        XCTAssertEqual(ext.electricalExtended.odometer?.sampleCount, 2)

        let standardEngineSpeedReq = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let engineTier2Items = ext.dynamicSummary(for: .engine).items.map(\.request)
        let thermalTier2Items = ext.dynamicSummary(for: .thermalManagement).items.map(\.request)
        let drivetrainTier2Items = ext.dynamicSummary(for: .drivetrain).items.map(\.request)
        let drivingTier2Items = ext.dynamicSummary(for: .drivingBehavior).items.map(\.request)
        let electricalTier2Items = ext.dynamicSummary(for: .electrical).items.map(\.request)

        XCTAssertTrue(engineTier2Items.contains(engineTier2Req))
        XCTAssertFalse(engineTier2Items.contains(standardEngineSpeedReq))
        XCTAssertTrue(thermalTier2Items.contains(OBDPIDRequest(service: 0x01, pid: 0x0F)))
        XCTAssertTrue(drivetrainTier2Items.contains(OBDPIDRequest(service: 0x01, pid: 0xA4)))
        XCTAssertFalse(drivetrainTier2Items.contains(standardEngineSpeedReq))
        XCTAssertTrue(drivingTier2Items.contains(drivingTier2Req))
        XCTAssertTrue(electricalTier2Items.contains(OBDPIDRequest(service: 0x01, pid: 0x2F)))

        XCTAssertEqual(output.extendedSampleCount(for: .engine), 18)
        XCTAssertEqual(output.extendedSampleCount(for: .thermalManagement), 5)
        XCTAssertEqual(output.extendedSampleCount(for: .drivetrain), 11)
        XCTAssertEqual(output.extendedSampleCount(for: .drivingBehavior), 14)
        XCTAssertEqual(output.extendedSampleCount(for: .electrical), 9)
    }

    /// P0 除外境界（非 `.verified` / `.localCustom` / `isDeprecated`）と未分類 PID の 5 系統非混入を検証します。
    ///
    /// 責務: 不適格サンプルと `resolveOptional == nil` 項目が Tier 1・Tier 2・件数集計に混入しないことを確認します。
    func testBuildEnforcesP0GuardsAndExcludesUnclassifiedFromAllFiveSystems() {
        let deprecatedReq = OBDPIDRequest(service: 0x22, pid: 0x1201, header: 0x7E0)
        let expDefReq = OBDPIDRequest(service: 0x22, pid: 0x1202, header: 0x7B0)
        let customDefReq = OBDPIDRequest(service: 0x22, pid: 0x1203, header: 0x7A3)
        let unclassifiedReq = OBDPIDRequest(service: 0x22, pid: 0x1999, header: 0x7FF)
        let nonDecodableReq = OBDPIDRequest(service: 0x01, pid: 0x2F)
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            deprecatedReq: makeDefinition(request: deprecatedReq, canonicalMetricKey: .fuelRailPressureRelative, isDeprecated: true),
            expDefReq: makeDefinition(request: expDefReq, canonicalMetricKey: .steeringAngle, verificationStatus: .experimental),
            customDefReq: makeDefinition(request: customDefReq, canonicalMetricKey: .linePressure, originKind: .localCustom),
            unclassifiedReq: makeDefinition(request: unclassifiedReq, canonicalMetricKey: nil, category: nil)
        ]
        let guardedSamples = [
            makeSample(seq: 1, req: OBDPIDRequest(service: 0x22, pid: 0x1204, header: 0x7E0), key: .coolingFanDuty, value: 45, status: .experimental),
            makeSample(seq: 2, req: OBDPIDRequest(service: 0x22, pid: 0x1205, header: 0x7E0), key: .batteryCurrent, value: -12, origin: .localCustom),
            makeSample(seq: 3, req: deprecatedReq, key: .fuelRailPressureRelative, value: 3_500),
            makeSample(seq: 4, req: expDefReq, key: .steeringAngle, value: 15),
            makeSample(seq: 5, req: customDefReq, key: .linePressure, value: 650),
            makeSample(seq: 6, req: nonDecodableReq, key: .fuelTankLevel, value: nil, isDecodable: false),
            makeSample(seq: 7, req: unclassifiedReq, key: nil, value: 123),
            makeSample(seq: 8, req: OBDPIDRequest(service: 0x22, pid: 0x1998, header: 0x7FF), key: nil, value: 456)
        ]

        let blockedOutput = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [makeCachedSession(samples: guardedSamples)],
            resolvedDefinitions: definitions
        )
        XCTAssertFalse(blockedOutput.extendedSnapshot.engineFuelTorque.hasAnyObservedData)
        XCTAssertTrue(blockedOutput.extendedSnapshot.thermalExtended.isEmpty)
        XCTAssertNil(blockedOutput.extendedSnapshot.drivetrainExtended.linePressure)
        XCTAssertNil(blockedOutput.extendedSnapshot.drivingChassisDynamics.steeringAngle)
        XCTAssertNil(blockedOutput.extendedSnapshot.electricalExtended.batteryCurrent)
        for category in OBDPIDCategory.allCases {
            XCTAssertTrue(blockedOutput.extendedSnapshot.dynamicSummary(for: category).items.isEmpty)
        }
        for system in AnalysisHubSystemKind.allCases {
            XCTAssertEqual(blockedOutput.extendedSampleCount(for: system), 0)
        }

        // 定義辞書に未登録でも、サンプル自体が .verified かつ非 .localCustom であれば採用される
        let noDefSample = makeSample(seq: 9, req: OBDPIDRequest(service: 0x22, pid: 0x1206, header: 0x7E0), key: .coolingFanDuty, value: 60)
        let allowedOutput = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [makeCachedSession(samples: [noDefSample])],
            resolvedDefinitions: [:]
        )
        XCTAssertEqual(allowedOutput.extendedSnapshot.thermalExtended.coolingFanDuty?.sampleCount, 1)
        XCTAssertEqual(allowedOutput.extendedSampleCount(for: .thermalManagement), 1)
    }

    /// #14 熱マネジメント系統から `.atFluidTemperature` と旧 `0x21/0x17`（ヘッダー有無）が除外されることを検証します。
    ///
    /// 責務: AT 油温指標が熱マネジメント Tier 1・Tier 2・件数集計へ一切混入しないことを確認します。
    func testBuildExcludesATFluidTemperatureAndLegacy2117FromThermalSystem() {
        let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let legacyHeaderATF = OBDPIDRequest(service: 0x21, pid: 0x17, header: 0x7E1)
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            extendedATF: makeDefinition(request: extendedATF, canonicalMetricKey: .atFluidTemperature, unit: "°C"),
            legacyATF: makeDefinition(request: legacyATF, canonicalMetricKey: .atFluidTemperature, unit: "°C"),
            legacyHeaderATF: makeDefinition(request: legacyHeaderATF, canonicalMetricKey: nil, unit: "°C")
        ]
        let samples = [
            makeSample(seq: 1, req: extendedATF, key: .atFluidTemperature, value: 88.0),
            makeSample(seq: 2, req: legacyATF, key: .atFluidTemperature, value: 86.0),
            makeSample(seq: 3, req: legacyHeaderATF, key: nil, value: 87.0)
        ]

        let output = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [makeCachedSession(samples: samples)],
            resolvedDefinitions: definitions
        )

        XCTAssertTrue(output.extendedSnapshot.thermalExtended.isEmpty)
        XCTAssertTrue(output.extendedSnapshot.dynamicSummary(for: .thermalManagement).items.isEmpty)
        XCTAssertEqual(output.extendedSampleCount(for: .thermalManagement), 0)
    }

    /// 複数セッションを結合した際に Tier 1（単一配列系・セッション配列系）と Tier 2 の集計が統合されることを検証します。
    ///
    /// 責務: 時系列昇順の複数セッション間でサンプル件数と最新値が正しく合算・更新されることを確認します。
    func testBuildCombinesMultipleSessionsAcrossTier1AndTier2() {
        let catReq = OBDPIDRequest(service: 0x01, pid: 0x3C)
        let steerReq = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)
        let currentReq = OBDPIDRequest(service: 0x22, pid: 0x10A1, header: 0x7E0)
        let tankReq = OBDPIDRequest(service: 0x01, pid: 0x2F)

        let session1 = makeCachedSession(
            offset: 0,
            samples: [
                makeSample(seq: 1, offset: 1, req: catReq, key: .catalystTemperatureB1S1, value: 400),
                makeSample(seq: 2, offset: 2, req: steerReq, key: .steeringAngle, value: 15),
                makeSample(seq: 3, offset: 3, req: currentReq, key: .batteryCurrent, value: -10)
            ]
        )
        let session2 = makeCachedSession(
            offset: 600,
            samples: [
                makeSample(seq: 1, offset: 601, req: catReq, key: .catalystTemperatureB1S1, value: 420),
                makeSample(seq: 2, offset: 602, req: catReq, key: .catalystTemperatureB1S1, value: 450),
                makeSample(seq: 3, offset: 603, req: steerReq, key: .steeringAngle, value: -30),
                makeSample(seq: 4, offset: 604, req: steerReq, key: .steeringAngle, value: 45),
                makeSample(seq: 5, offset: 605, req: currentReq, key: .batteryCurrent, value: 12),
                makeSample(seq: 6, offset: 606, req: currentReq, key: .batteryCurrent, value: 20),
                makeSample(seq: 7, offset: 607, req: tankReq, key: .fuelTankLevel, value: 75)
            ]
        )

        let output = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [session1, session2],
            resolvedDefinitions: [:]
        )

        XCTAssertEqual(output.extendedSnapshot.thermalExtended.analyzedSessionCount, 2)
        XCTAssertEqual(output.extendedSnapshot.thermalExtended.catalystTemperatureB1S1?.sampleCount, 3)
        XCTAssertEqual(output.extendedSnapshot.thermalExtended.catalystTemperatureB1S1?.latestValue, 450)
        XCTAssertEqual(output.extendedSnapshot.drivingChassisDynamics.analyzedSessionCount, 2)
        XCTAssertEqual(output.extendedSnapshot.drivingChassisDynamics.steeringAngle?.sampleCount, 3)
        XCTAssertEqual(output.extendedSnapshot.electricalExtended.batteryCurrent?.statistics.sampleCount, 3)
        XCTAssertEqual(output.extendedSnapshot.electricalExtended.batteryCurrent?.statistics.latestValue, 20)
        XCTAssertEqual(output.extendedSampleCount(for: .thermalManagement), 3)
        XCTAssertEqual(output.extendedSampleCount(for: .drivingBehavior), 3)
        XCTAssertEqual(output.extendedSampleCount(for: .electrical), 4)
    }

    /// `mergeHubSystemInputs` の標準維持・拡張のみ判定（`hasExtendedDataOnly`）・0 件防御を検証します。
    ///
    /// 責務: 標準 PID あり系統の不変維持、標準なし＋拡張あり系統のフラグ付与、データ 0 件時の非点灯を確認します。
    func testMergeHubSystemInputsPreservesStandardAndMarksExtendedDataOnly() {
        let standardInputs: [AnalysisHubDomainInputs.SystemInput] = [
            .init(
                kind: .engine, hasData: true, observationStabilityScore: 84.5, sampleCount: 120,
                highlightSummaryKey: "engine.ok", attentionTopicCount: 1, weight: 0.25
            ),
            .init(kind: .thermalManagement, hasData: false),
            .init(kind: .drivetrain, hasData: false),
            .init(kind: .drivingBehavior, hasData: false),
            .init(
                kind: .electrical, hasData: true, observationStabilityScore: 91.0, sampleCount: 40,
                highlightSummaryKey: "electrical.ok", attentionTopicCount: 0, weight: 0.15
            )
        ]

        let merged = AnalysisWorkspaceExtendedSnapshotBuilder.mergeHubSystemInputs(
            standardInputs,
            extendedSampleCountsBySystem: [.engine: 14, .thermalManagement: 6, .drivetrain: 0, .electrical: -3]
        )

        XCTAssertEqual(merged.count, 5)

        // 標準あり＋拡張あり: 標準指標 100% 維持、hasExtendedDataOnly == false
        XCTAssertTrue(merged[0].hasData)
        XCTAssertEqual(merged[0].observationStabilityScore, 84.5)
        XCTAssertEqual(merged[0].sampleCount, 120)
        XCTAssertEqual(merged[0].highlightSummaryKey, "engine.ok")
        XCTAssertEqual(merged[0].attentionTopicCount, 1)
        XCTAssertEqual(merged[0].weight, 0.25)
        XCTAssertFalse(merged[0].hasExtendedDataOnly)
        XCTAssertEqual(merged[0].extendedSampleCount, 14)

        // 標準なし＋拡張あり: hasExtendedDataOnly == true、insufficient_data キー設定
        XCTAssertFalse(merged[1].hasData)
        XCTAssertNil(merged[1].observationStabilityScore)
        XCTAssertEqual(merged[1].sampleCount, 0)
        XCTAssertEqual(merged[1].highlightSummaryKey, "analysis.hub.system.insufficient_data")
        XCTAssertEqual(merged[1].attentionTopicCount, 0)
        XCTAssertNil(merged[1].weight)
        XCTAssertTrue(merged[1].hasExtendedDataOnly)
        XCTAssertEqual(merged[1].extendedSampleCount, 6)

        // 標準なし＋拡張 0 件 / 未登録: そのまま維持
        XCTAssertEqual(merged[2], standardInputs[2])
        XCTAssertFalse(merged[2].hasExtendedDataOnly)
        XCTAssertEqual(merged[3], standardInputs[3])
        XCTAssertFalse(merged[3].hasExtendedDataOnly)

        // 負値は 0 へクランプ
        XCTAssertTrue(merged[4].hasData)
        XCTAssertFalse(merged[4].hasExtendedDataOnly)
        XCTAssertEqual(merged[4].extendedSampleCount, 0)
    }

    // MARK: - Test Fixtures

    /// エンジン系統（VVT 4 チャネル・ノック・ラフネス・失火・燃圧/燃費・Tier 2）の検証サンプル列を生成します。
    ///
    /// 責務: エンジン Tier 1 全 3 ポリシーおよび重複排除付き Tier 2 の動作検証用データを構築します。
    private func makeEngineSamples(tier2Request: OBDPIDRequest) -> [SessionTelemetrySampleInput] {
        let specs: [(Int64, OBDPIDRequest, CanonicalMetricKey?, Double, TimeInterval)] = [
            (1, OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0), .vvtIntakeAngleBank1, 10, 0),
            (2, OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0), .vvtIntakeAngleBank1, 12, 1),
            (3, OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0), .vvtIntakeTargetBank1, 11, 0),
            (4, OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0), .vvtIntakeTargetBank1, 13, 1),
            (5, OBDPIDRequest(service: 0x22, pid: 0x1012, header: 0x7E0), .vvtExhaustAngleBank1, -5, 0),
            (6, OBDPIDRequest(service: 0x22, pid: 0x1013, header: 0x7E0), .vvtExhaustTargetBank1, -4, 0),
            (7, OBDPIDRequest(service: 0x22, pid: 0x1014, header: 0x7E0), .vvtIntakeAngleBank2, 9, 0),
            (8, OBDPIDRequest(service: 0x22, pid: 0x1015, header: 0x7E0), .vvtExhaustAngleBank2, -3, 0),
            (9, OBDPIDRequest(service: 0x22, pid: 0x1016, header: 0x7E0), .knockCorrection, 0.5, 0),
            (10, OBDPIDRequest(service: 0x22, pid: 0x1017, header: 0x7E0), .knockRetard, -1.0, 0),
            (11, OBDPIDRequest(service: 0x22, pid: 0x1018, header: 0x7E0), .cylinderRoughnessCyl1, 1, 0),
            (12, OBDPIDRequest(service: 0x22, pid: 0x1018, header: 0x7E0), .cylinderRoughnessCyl1, 2, 1),
            (13, OBDPIDRequest(service: 0x22, pid: 0x1019, header: 0x7E0), .misfireCountCyl1, 0, 0),
            (14, OBDPIDRequest(service: 0x01, pid: 0x22), .fuelRailPressureRelative, 4_000, 0),
            (15, OBDPIDRequest(service: 0x01, pid: 0x22), .fuelRailPressureRelative, 4_200, 1),
            (16, OBDPIDRequest(service: 0x01, pid: 0x5E), .engineFuelRate, 3.2, 0),
            (17, tier2Request, nil, 101.3, 0),
            (18, tier2Request, nil, 102.0, 1)
        ]
        return specs.map { makeSample(seq: $0.0, offset: $0.4, req: $0.1, key: $0.2, value: $0.3) }
    }

    /// 熱マネジメントおよび駆動・ミッション系統の Tier 1・Tier 2 検証サンプル列を生成します。
    ///
    /// 責務: 触媒温度・ファン・トルコン結合・ギア/シフト/クラッチ/ライン圧・未消費 Tier 2 データを構築します。
    private func makeThermalAndDrivetrainSamples() -> [SessionTelemetrySampleInput] {
        let specs: [(Int64, OBDPIDRequest, CanonicalMetricKey?, Double, TimeInterval)] = [
            (20, OBDPIDRequest(service: 0x01, pid: 0x3C), .catalystTemperatureB1S1, 410, 0),
            (21, OBDPIDRequest(service: 0x01, pid: 0x3C), .catalystTemperatureB1S1, 430, 1),
            (22, OBDPIDRequest(service: 0x22, pid: 0x1020, header: 0x7E0), .coolingFanDuty, 35, 0),
            (23, OBDPIDRequest(service: 0x01, pid: 0x0F), .intakeAirTemperature, 24, 0),
            (24, OBDPIDRequest(service: 0x01, pid: 0x0F), .intakeAirTemperature, 25, 1),
            (25, OBDPIDRequest(service: 0x01, pid: 0x0C), .engineSpeed, 2_400, 0),
            (26, OBDPIDRequest(service: 0x01, pid: 0x0C), .engineSpeed, 2_500, 1),
            (27, OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7A3), .turbineSpeed, 2_200, 0),
            (28, OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7A3), .turbineSpeed, 2_350, 1),
            (29, OBDPIDRequest(service: 0x22, pid: 0x1031, header: 0x7A3), .gearPosition, 3, 0),
            (30, OBDPIDRequest(service: 0x22, pid: 0x1031, header: 0x7A3), .gearPosition, 4, 1),
            (31, OBDPIDRequest(service: 0x22, pid: 0x1032, header: 0x7A3), .shiftPosition, 4, 0),
            (32, OBDPIDRequest(service: 0x22, pid: 0x1033, header: 0x7A3), .clutchSwitch, 1, 0),
            (33, OBDPIDRequest(service: 0x22, pid: 0x1034, header: 0x7A3), .lockupClutchState, 1, 0),
            (34, OBDPIDRequest(service: 0x22, pid: 0x1035, header: 0x7A3), .linePressure, 780, 0),
            (35, OBDPIDRequest(service: 0x22, pid: 0x1035, header: 0x7A3), .linePressure, 810, 1),
            (36, OBDPIDRequest(service: 0x01, pid: 0xA4), .currentGear, 1.05, 0),
            (37, OBDPIDRequest(service: 0x01, pid: 0xA4), .currentGear, 1.05, 1)
        ]
        return specs.map { makeSample(seq: $0.0, offset: $0.4, req: $0.1, key: $0.2, value: $0.3) }
    }

    /// 走行・ドライビングおよび電装・ヘルス系統の Tier 1・Tier 2 検証サンプル列を生成します。
    ///
    /// 責務: シャシー 10 指標・電装 5 指標および未消費 Tier 2 データを構築します。
    private func makeDrivingAndElectricalSamples(tier2Request: OBDPIDRequest) -> [SessionTelemetrySampleInput] {
        let specs: [(Int64, OBDPIDRequest, CanonicalMetricKey?, Double, TimeInterval, String?)] = [
            (40, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0), .steeringAngle, -20, 0, "°"),
            (41, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0), .steeringAngle, 25, 1, "°"),
            (42, OBDPIDRequest(service: 0x22, pid: 0x1040, header: 0x7B0), .brakeSwitch, 1, 0, "state"),
            (43, OBDPIDRequest(service: 0x22, pid: 0x1040, header: 0x7B0), .brakeSwitch, 0, 1, "state"),
            (44, OBDPIDRequest(service: 0x22, pid: 0x1041, header: 0x7B0), .brakePressure, 450, 0, "kPa"),
            (45, OBDPIDRequest(service: 0x22, pid: 0x1042, header: 0x7B0), .wheelSpeedFL, 60, 0, "km/h"),
            (46, OBDPIDRequest(service: 0x22, pid: 0x1043, header: 0x7B0), .wheelSpeedFR, 60, 0, "km/h"),
            (47, OBDPIDRequest(service: 0x22, pid: 0x1044, header: 0x7B0), .wheelSpeedRL, 60, 0, "km/h"),
            (48, OBDPIDRequest(service: 0x22, pid: 0x1045, header: 0x7B0), .wheelSpeedRR, 60, 0, "km/h"),
            (49, OBDPIDRequest(service: 0x22, pid: 0x1046, header: 0x7B0), .lateralAcceleration, 1.2, 0, "m/s²"),
            (50, OBDPIDRequest(service: 0x22, pid: 0x1047, header: 0x7B0), .longitudinalAcceleration, 0.8, 0, "m/s²"),
            (51, OBDPIDRequest(service: 0x22, pid: 0x1048, header: 0x7B0), .yawRate, 3.4, 0, "°/s"),
            (52, tier2Request, nil, 12.5, 0, "%"),
            (53, tier2Request, nil, 14.0, 1, "%"),
            (54, OBDPIDRequest(service: 0x22, pid: 0x1050, header: 0x7E0), .batteryCurrent, -8.5, 0, "A"),
            (55, OBDPIDRequest(service: 0x22, pid: 0x1050, header: 0x7E0), .batteryCurrent, 14.2, 1, "A"),
            (56, OBDPIDRequest(service: 0x22, pid: 0x1051, header: 0x7E0), .batteryTemperature, 28, 0, "°C"),
            (57, OBDPIDRequest(service: 0x22, pid: 0x1052, header: 0x7E0), .batterySOC, 82, 0, "%"),
            (58, OBDPIDRequest(service: 0x22, pid: 0x1053, header: 0x7E0), .alternatorDuty, 48, 0, "%"),
            (59, OBDPIDRequest(service: 0x01, pid: 0xA6), .odometer, 12_340, 0, "km"),
            (60, OBDPIDRequest(service: 0x01, pid: 0xA6), .odometer, 12_342, 1, "km"),
            (61, OBDPIDRequest(service: 0x01, pid: 0x2F), .fuelTankLevel, 68, 0, "%"),
            (62, OBDPIDRequest(service: 0x01, pid: 0x2F), .fuelTankLevel, 67, 1, "%")
        ]
        return specs.map { makeSample(seq: $0.0, offset: $0.4, req: $0.1, key: $0.2, value: $0.3, unit: $0.5) }
    }

    /// テスト用の `AnalysisCachedSession` を生成します。
    ///
    /// 責務: 開始時刻・終了状態・テレメトリサンプル列を設定したローカル Raw 保持済みセッションを返します。
    private func makeCachedSession(
        offset: TimeInterval = 0,
        samples: [SessionTelemetrySampleInput]
    ) -> AnalysisCachedSession {
        var session = ConnectionSession(accountIdentifier: "extended-snapshot-test", startedAt: baseDate.addingTimeInterval(offset))
        session.endedAt = baseDate.addingTimeInterval(offset + 60)
        session.endReason = .userDisconnected
        let fingerprint = AnalysisSessionFingerprint(session: session, snapshot: nil, elevationSampleCount: 0)
        return AnalysisCachedSession(
            fingerprint: fingerprint, observedPIDRequests: Set(samples.map(\.request)), session: session,
            telemetrySamples: samples, electricalSamples: [], milOnDistanceKilometers: nil,
            distanceSinceCodesClearedKilometers: nil, elevationSpeedSamples: [], obdAmbientCelsius: nil,
            environmentSnapshot: nil, environmentSummary: nil
        )
    }

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: 連番・時刻・PID・共通指標キー・値・検証状態・由来区分を指定した観測サンプルを返します。
    private func makeSample(
        seq: Int64,
        offset: TimeInterval = 0,
        req: OBDPIDRequest,
        key: CanonicalMetricKey?,
        value: Double?,
        unit: String? = nil,
        status: OBDPIDVerificationStatus = .verified,
        origin: OBDPIDOriginKind = .officialAdmin,
        isDecodable: Bool = true
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            request: req,
            nameKey: key.map { "metric.\($0.rawValue)" },
            value: value,
            unit: unit,
            canonicalMetricKey: key?.rawValue,
            verificationStatus: status,
            isDecodable: isDecodable,
            originKind: origin
        )
    }

    /// テスト用の `OBDPIDDefinition` を生成します。
    ///
    /// 責務: 解決済み PID 定義辞書の検証に必要な属性を簡潔に初期化します。
    private func makeDefinition(
        request: OBDPIDRequest,
        canonicalMetricKey: CanonicalMetricKey? = nil,
        category: OBDPIDCategory? = nil,
        nameKey: String = "pid.test",
        unit: String = "",
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: request.service,
            pid: request.pid,
            header: request.header,
            canonicalMetricKey: canonicalMetricKey?.rawValue,
            category: category,
            nameKey: nameKey,
            requiredByteCount: 1,
            formula: "A",
            unit: unit,
            minimumValue: nil,
            maximumValue: nil,
            verificationStatus: verificationStatus,
            isDeprecated: isDeprecated,
            sourceURI: "test://extended-snapshot-builder",
            revision: 1,
            originKind: originKind
        )
    }
}
