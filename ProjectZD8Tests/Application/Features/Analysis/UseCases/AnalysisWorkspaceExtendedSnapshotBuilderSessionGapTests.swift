import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisWorkspaceExtendedSnapshotBuilder` のセッション間ギャップ非汚染および早期不調兆候ハブ統合を検証します。
final class AnalysisWorkspaceExtendedSnapshotBuilderSessionGapTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_760_150_000)

    /// 複数セッション間に 3 時間の空白があるときに `medianGapSeconds`・`joinToleranceSeconds`・`samplingNote` が汚染されないことを検証します。
    ///
    /// 責務: セッション単位注入により全ポリシーの実測間隔（1.0 秒）および結合許容窓（2.5 秒）が維持されることを確認します。
    func testBuildAcrossLongSessionGapPreservesMedianGapToleranceAndSamplingNote() {
        let engineTier2Req = OBDPIDRequest(service: 0x22, pid: 0x11A1, header: 0x7E0)
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            engineTier2Req: OBDPIDDefinition(
                service: engineTier2Req.service, pid: engineTier2Req.pid, header: engineTier2Req.header,
                category: .engine, nameKey: "custom.engine.tier2", requiredByteCount: 1, formula: "A",
                unit: "kPa", minimumValue: nil, maximumValue: nil, verificationStatus: .verified,
                isDeprecated: false, sourceURI: "test://gap", revision: 1, originKind: .officialAdmin
            )
        ]

        let s1Samples = makeSessionSamples(offset: 0, startSeq: 1, tier2Request: engineTier2Req)
        let s2Samples = makeSessionSamples(offset: 10_800, startSeq: 100, tier2Request: engineTier2Req)
        let output = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [makeCachedSession(offset: 0, samples: s1Samples), makeCachedSession(offset: 10_800, samples: s2Samples)],
            resolvedDefinitions: definitions
        )
        let ext = output.extendedSnapshot

        XCTAssertEqual(ext.engineVVTAndKnock.intakeBank1.deviation?.joinToleranceSeconds ?? -1, 2.5, accuracy: 1e-9)
        XCTAssertEqual(ext.engineVVTAndKnock.intakeBank1.actual?.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(ext.engineCylinderRoughness.roughness.observation(for: .cylinder1)?.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(ext.engineFuelTorque.fuelRailPressureRelative?.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(ext.thermalExtended.catalystTemperatureB1S1?.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(ext.thermalExtended.catalystTemperatureB1S1?.samplingNote, "実測中央サンプリング間隔 約 1.0 秒に基づく補間限界あり")
        XCTAssertEqual(ext.drivetrainExtended.torqueConverter?.toleranceSeconds ?? -1, 2.5, accuracy: 1e-9)
        XCTAssertEqual(ext.dynamicSummary(for: .engine).items.first?.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
    }

    /// `mergeHubSystemInputs` に早期不調兆候ありのスナップショットを渡した際の標準減点と拡張のみ反映を検証します。
    ///
    /// 責務: 標準データあり時のスコア減点（0.0 下限クランプ）・attention 加算・キー更新、および拡張のみ系統への兆候反映を確認します。
    func testMergeHubSystemInputsAppliesExtendedHealthSignalsForStandardAndExtendedOnlySystems() {
        let misfireReq = OBDPIDRequest(service: 0x22, pid: 0x1019, header: 0x7E0)
        let catalystReq = OBDPIDRequest(service: 0x01, pid: 0x3C)
        let abnormalOutput = AnalysisWorkspaceExtendedSnapshotBuilder.build(
            analyzedSessions: [makeCachedSession(offset: 0, samples: [
                makeSample(seq: 1, offset: 0, req: misfireReq, key: .misfireCountCyl1, value: 0),
                makeSample(seq: 2, offset: 1, req: misfireReq, key: .misfireCountCyl1, value: 2),
                makeSample(seq: 3, offset: 0, req: catalystReq, key: .catalystTemperatureB1S1, value: 960)
            ])],
            resolvedDefinitions: [:]
        )

        let standardInputs: [AnalysisHubDomainInputs.SystemInput] = [
            .init(
                kind: .engine, hasData: true, observationStabilityScore: 15.0, sampleCount: 50,
                highlightSummaryKey: "analysis.hub.system.engine.highlight.stable", attentionTopicCount: 1, weight: 0.25
            ),
            .init(kind: .thermalManagement, hasData: false),
            .init(
                kind: .drivetrain, hasData: true, observationStabilityScore: 88.0, sampleCount: 30,
                highlightSummaryKey: "analysis.hub.system.drivetrain.highlight.stable", attentionTopicCount: 0, weight: 0.20
            ),
            .init(kind: .drivingBehavior, hasData: false),
            .init(kind: .electrical, hasData: false)
        ]

        let merged = AnalysisWorkspaceExtendedSnapshotBuilder.mergeHubSystemInputs(
            standardInputs,
            extendedSnapshot: abnormalOutput.extendedSnapshot,
            extendedSampleCountsBySystem: abnormalOutput.extendedSampleCountsBySystem
        )

        XCTAssertEqual(merged[0].observationStabilityScore, 0.0)
        XCTAssertEqual(merged[0].attentionTopicCount, 2)
        XCTAssertEqual(merged[0].highlightSummaryKey, "analysis.hub.system.engine.highlight.attention")

        XCTAssertFalse(merged[1].hasData)
        XCTAssertTrue(merged[1].hasExtendedDataOnly)
        XCTAssertEqual(merged[1].extendedSampleCount, 1)
        XCTAssertEqual(merged[1].attentionTopicCount, 1)
        XCTAssertEqual(merged[1].highlightSummaryKey, "analysis.hub.system.thermal.highlight.attention")

        XCTAssertEqual(merged[2], standardInputs[2])
    }

    /// 1 セッション分の 1.0 秒間隔マルチ系統サンプルを構築します。
    ///
    /// 責務: VVT・ラフネス・燃圧・触媒・トルコン・Tier 2 のギャップ検証サンプルを生成します。
    private func makeSessionSamples(
        offset: TimeInterval,
        startSeq: Int64,
        tier2Request: OBDPIDRequest
    ) -> [SessionTelemetrySampleInput] {
        let specs: [(OBDPIDRequest, CanonicalMetricKey?, Double, TimeInterval)] = [
            (OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0), .vvtIntakeAngleBank1, 10, 0),
            (OBDPIDRequest(service: 0x22, pid: 0x1010, header: 0x7E0), .vvtIntakeAngleBank1, 12, 1),
            (OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0), .vvtIntakeTargetBank1, 11, 0),
            (OBDPIDRequest(service: 0x22, pid: 0x1011, header: 0x7E0), .vvtIntakeTargetBank1, 13, 1),
            (OBDPIDRequest(service: 0x22, pid: 0x1018, header: 0x7E0), .cylinderRoughnessCyl1, 1, 0),
            (OBDPIDRequest(service: 0x22, pid: 0x1018, header: 0x7E0), .cylinderRoughnessCyl1, 2, 1),
            (OBDPIDRequest(service: 0x01, pid: 0x22), .fuelRailPressureRelative, 4_000, 0),
            (OBDPIDRequest(service: 0x01, pid: 0x22), .fuelRailPressureRelative, 4_100, 1),
            (OBDPIDRequest(service: 0x01, pid: 0x3C), .catalystTemperatureB1S1, 410, 0),
            (OBDPIDRequest(service: 0x01, pid: 0x3C), .catalystTemperatureB1S1, 430, 1),
            (OBDPIDRequest(service: 0x01, pid: 0x0C), .engineSpeed, 2_000, 0),
            (OBDPIDRequest(service: 0x01, pid: 0x0C), .engineSpeed, 2_200, 1),
            (OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7A3), .turbineSpeed, 1_800, 0),
            (OBDPIDRequest(service: 0x22, pid: 0x1030, header: 0x7A3), .turbineSpeed, 1_900, 1),
            (tier2Request, nil, 100, 0),
            (tier2Request, nil, 101, 1)
        ]
        return specs.enumerated().map { idx, spec in
            makeSample(seq: startSeq + Int64(idx), offset: offset + spec.3, req: spec.0, key: spec.1, value: spec.2)
        }
    }

    /// テスト用の `AnalysisCachedSession` を生成します。
    ///
    /// 責務: 開始・終了時刻とテレメトリサンプルを設定したローカル保持済みセッションを返します。
    private func makeCachedSession(offset: TimeInterval, samples: [SessionTelemetrySampleInput]) -> AnalysisCachedSession {
        var session = ConnectionSession(accountIdentifier: "extended-gap-test", startedAt: baseDate.addingTimeInterval(offset))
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
    /// 責務: 時刻・PID・キー・値を設定した検証済みサンプルを構築します。
    private func makeSample(
        seq: Int64, offset: TimeInterval, req: OBDPIDRequest, key: CanonicalMetricKey?, value: Double
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq, observedAt: baseDate.addingTimeInterval(offset), request: req,
            nameKey: key.map { "metric.\($0.rawValue)" }, value: value, unit: nil,
            canonicalMetricKey: key?.rawValue, verificationStatus: .verified,
            isDecodable: true, originKind: .officialAdmin
        )
    }
}
