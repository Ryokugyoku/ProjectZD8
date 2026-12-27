import Foundation
import XCTest
@testable import ZD8Domain

/// `EngineFuelTorqueDiagnosticsPolicy` の燃圧・トルク・燃料消費率・EGR 統計と P0 境界を検証します。
final class EngineFuelTorqueDiagnosticsPolicyTests: XCTestCase {
    private let policy = EngineFuelTorqueDiagnosticsPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 5_200_000)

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
        nameKey: String = "obd.pid.fuel.test",
        unit: String = "kPa",
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        masterSource: OBDPIDMasterSource = .bundled,
        revision: Int = 1,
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

    /// 空入力時の 0 件非ゼロ化防御と負数クランプを検証します。
    ///
    /// 責務: サンプル 0 件時に全 7 指標が `nil` となり、負の除外件数が 0 に正規化されることを確認します。
    func testEmptySamplesAndNegativeClamping() {
        let result = policy.analyze(samples: [])
        XCTAssertFalse(result.hasAnyObservedData)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 0)
        XCTAssertTrue(result.allObservedMetrics.isEmpty)
        XCTAssertTrue(result.fuelPressureObservations.isEmpty)
        for kind in EngineFuelTorqueDiagnosticsPolicy.MetricKind.allCases {
            XCTAssertNil(result.observation(for: kind))
        }

        let clamped = EngineFuelTorqueDiagnosticsPolicy.Result(
            fuelRailPressureRelative: nil, fuelRailGaugePressure: nil, fuelRailAbsolutePressure: nil,
            actualEngineTorque: nil, engineReferenceTorque: nil, engineFuelRate: nil, commandedEGR: nil,
            excludedUnverifiedOrLocalCount: -8
        )
        XCTAssertEqual(clamped.excludedUnverifiedOrLocalCount, 0)
    }

    /// 燃圧 3 種・実/参照トルク・燃料消費率・EGR の標準 PID フォールバック解決と統計算出を検証します。
    ///
    /// 責務: `canonicalMetricKey` 未指定の標準 `01/xx` PID が 7 指標すべてへ解決され、各統計と順序が正しいことを確認します。
    func testAllSevenMetricsStandardPIDFallbackAndStatistics() throws {
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x22), value: 350.0),
            makeSample(sequence: 2, offsetSeconds: 1, request: OBDPIDRequest(service: 0x01, pid: 0x22), value: 450.0),
            makeSample(sequence: 3, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x23), value: 12000.0),
            makeSample(sequence: 4, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x59), value: 18500.0),
            makeSample(sequence: 5, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x62), value: -15.0),
            makeSample(sequence: 6, offsetSeconds: 1, request: OBDPIDRequest(service: 0x01, pid: 0x62), value: 65.0),
            makeSample(sequence: 7, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x63), value: 250.0),
            makeSample(sequence: 8, offsetSeconds: 10, request: OBDPIDRequest(service: 0x01, pid: 0x63), value: 250.0),
            makeSample(sequence: 9, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x5E), value: 1.8),
            makeSample(sequence: 10, offsetSeconds: 1, request: OBDPIDRequest(service: 0x01, pid: 0x5E), value: 4.2),
            makeSample(sequence: 11, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x2C), value: 0.0),
            makeSample(sequence: 12, offsetSeconds: 1, request: OBDPIDRequest(service: 0x01, pid: 0x2C), value: 18.5)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertTrue(result.hasAnyObservedData)
        XCTAssertEqual(result.allObservedMetrics.map(\.kind), EngineFuelTorqueDiagnosticsPolicy.MetricKind.allCases)
        XCTAssertEqual(result.fuelPressureObservations.map(\.kind), [
            .fuelRailPressureRelative, .fuelRailGaugePressure, .fuelRailAbsolutePressure
        ])

        for kind in EngineFuelTorqueDiagnosticsPolicy.MetricKind.allCases {
            let obs = try XCTUnwrap(result.observation(for: kind))
            XCTAssertEqual(obs.id, kind.rawValue)
            XCTAssertTrue(obs.evidence.limitations.contains(where: { $0.contains("良否断定を行うものではありません") }))
        }
        XCTAssertEqual(result.fuelRailPressureRelative?.medianValue, 400.0)
        XCTAssertEqual(result.fuelRailPressureRelative?.unit, "kPa")
        XCTAssertEqual(result.fuelRailGaugePressure?.latestValue, 12000.0)
        XCTAssertEqual(result.fuelRailAbsolutePressure?.latestValue, 18500.0)
        XCTAssertEqual(result.actualEngineTorque?.minValue, -15.0)
        XCTAssertEqual(result.actualEngineTorque?.maxValue, 65.0)
        XCTAssertEqual(result.actualEngineTorque?.unit, "%")
        XCTAssertEqual(result.engineReferenceTorque?.latestValue, 250.0)
        XCTAssertEqual(result.engineReferenceTorque?.medianGapSeconds, 10.0)
        XCTAssertEqual(result.engineReferenceTorque?.unit, "Nm")
        XCTAssertEqual(result.engineFuelRate?.latestValue, 4.2)
        XCTAssertEqual(result.engineFuelRate?.unit, "L/h")
        XCTAssertEqual(result.commandedEGR?.maxValue, 18.5)
        XCTAssertEqual(result.commandedEGR?.unit, "%")
    }

    /// ヘッダー・サービス条件によるフォールバック制限と明示キー優先を検証します。
    ///
    /// 責務: CAN ヘッダー付き・Service 0x22・対象外 PID はキー未指定では無視され、明示キー指定時は対象化されることを確認します。
    func testHeaderServiceFallbackConstraintsAndExplicitKey() throws {
        let headeredWithoutKey = OBDPIDRequest(service: 0x01, pid: 0x22, header: 0x7E0)
        let udsWithoutKey = OBDPIDRequest(service: 0x22, pid: 0x0022)
        let nonTargetStandard = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let explicitExt = OBDPIDRequest(service: 0x22, pid: 0x1301, header: 0x7E0)

        let samples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0, request: headeredWithoutKey, value: 300.0, verificationStatus: .experimental),
            makeSample(sequence: 2, offsetSeconds: 0, request: udsWithoutKey, value: 310.0, originKind: .localCustom),
            makeSample(sequence: 3, offsetSeconds: 0, request: nonTargetStandard, value: 2000.0),
            makeSample(sequence: 4, offsetSeconds: 0, request: explicitExt, value: 14.5, canonicalMetricKey: CanonicalMetricKey.commandedEGR.rawValue)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 0)
        XCTAssertNil(result.fuelRailPressureRelative)
        let egr = try XCTUnwrap(result.commandedEGR)
        XCTAssertEqual(egr.sampleCount, 1)
        XCTAssertEqual(egr.latestValue, 14.5)
    }

    /// メタデータ優先順位・空白トリム・PID 昇順重複排除・抽出条件列挙を検証します。
    ///
    /// 責務: `definition` と `sample` 混在時に期待通り単位・表示名・由来・リビジョン・時刻順が決定論的に集約されることを確認します。
    func testMetadataPriorityTrimmingAndEvidenceConsistency() throws {
        let reqStd = OBDPIDRequest(service: 0x01, pid: 0x5E)
        let reqExt = OBDPIDRequest(service: 0x22, pid: 0x1400, header: 0x7E0)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqExt: makeDefinition(
                request: reqExt, canonicalMetricKey: CanonicalMetricKey.engineFuelRate.rawValue,
                nameKey: "obd.pid.ext.fuel_rate", unit: "L/h", masterSource: .cloudkitPublic,
                revision: 5, originKind: .communityApproved
            )
        ]

        let samples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 3, offsetSeconds: 2.0, request: reqStd, value: 3.0, nameKey: "  ", unit: "  "),
            makeSample(sequence: 1, offsetSeconds: 0.0, request: reqExt, value: 1.5, unit: "gal/h", originKind: .communityApproved),
            makeSample(sequence: 2, offsetSeconds: 2.0, request: reqStd, value: 2.0, nameKey: "  ", unit: "  ")
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)
        let fuel = try XCTUnwrap(result.engineFuelRate)
        XCTAssertEqual(fuel.sampleCount, 3)
        XCTAssertEqual(fuel.latestValue, 3.0)
        XCTAssertEqual(fuel.unit, "L/h")
        XCTAssertEqual(fuel.evidence.usedPIDs.map(\.request), [reqStd, reqExt])
        XCTAssertEqual(fuel.evidence.usedPIDs[0].label, "01 5E")
        XCTAssertEqual(fuel.evidence.usedPIDs[1].label, "obd.pid.ext.fuel_rate")
        XCTAssertEqual(fuel.evidence.usedPIDs[1].definitionRevision, 5)
        XCTAssertTrue(fuel.evidence.extractionConditions.contains("定義由来: communityApproved, officialAdmin"))
        XCTAssertTrue(fuel.evidence.extractionConditions.contains("定義リビジョン: rev.5"))

        // sample.nameKey フォールバック（definition 未解決時）
        let torqueRes = policy.analyze(samples: [
            makeSample(sequence: 1, offsetSeconds: 0, request: OBDPIDRequest(service: 0x01, pid: 0x62), value: 30.0, nameKey: "sample.torque")
        ])
        XCTAssertEqual(torqueRes.actualEngineTorque?.evidence.usedPIDs.first?.label, "sample.torque")
    }

    /// 対象 PID 先決計上・P0 境界除外・非有限/範囲外除外を検証します。
    ///
    /// 責務: 対象外 PID が `excludedUnverifiedOrLocalCount` に含まれず、対象 PID の不適格/範囲外データが除外されることを確認します。
    func testP0TargetFirstExclusionAndBoundsValidation() throws {
        let fuelGaugeReq = OBDPIDRequest(service: 0x01, pid: 0x23)
        let torqueReq = OBDPIDRequest(service: 0x01, pid: 0x62)
        let otherReq = OBDPIDRequest(service: 0x01, pid: 0x05)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            fuelGaugeReq: makeDefinition(
                request: fuelGaugeReq, canonicalMetricKey: CanonicalMetricKey.fuelRailGaugePressure.rawValue,
                unit: "kPa", minimumValue: 0.0, maximumValue: 30000.0, revision: 3, originKind: .officialAdmin
            ),
            torqueReq: makeDefinition(
                request: torqueReq, canonicalMetricKey: CanonicalMetricKey.actualEngineTorque.rawValue,
                unit: "%", isDeprecated: true
            ),
            otherReq: makeDefinition(
                request: otherReq, canonicalMetricKey: CanonicalMetricKey.engineCoolantTemperature.rawValue,
                verificationStatus: .experimental, originKind: .localCustom
            )
        ]

        let samples: [SessionTelemetrySampleInput] = [
            makeSample(sequence: 1, offsetSeconds: 0, request: otherReq, value: 85.0, verificationStatus: .experimental, originKind: .localCustom),
            makeSample(sequence: 2, offsetSeconds: 0, request: fuelGaugeReq, value: 5000.0, verificationStatus: .experimental),
            makeSample(sequence: 3, offsetSeconds: 0, request: fuelGaugeReq, value: 5000.0, originKind: .localCustom),
            makeSample(sequence: 4, offsetSeconds: 0, request: torqueReq, value: 40.0),
            makeSample(sequence: 5, offsetSeconds: 1, request: fuelGaugeReq, value: .nan),
            makeSample(sequence: 6, offsetSeconds: 1, request: fuelGaugeReq, value: .infinity),
            makeSample(sequence: 7, offsetSeconds: 1, request: fuelGaugeReq, value: nil),
            makeSample(sequence: 8, offsetSeconds: 1, request: fuelGaugeReq, value: 5000.0, isDecodable: false),
            makeSample(sequence: 9, offsetSeconds: 1, request: fuelGaugeReq, value: -10.0),
            makeSample(sequence: 10, offsetSeconds: 1, request: fuelGaugeReq, value: 35000.0),
            makeSample(sequence: 11, offsetSeconds: 2, request: fuelGaugeReq, value: 15000.0)
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 3)
        XCTAssertNil(result.actualEngineTorque)
        let gauge = try XCTUnwrap(result.fuelRailGaugePressure)
        XCTAssertEqual(gauge.sampleCount, 1)
        XCTAssertEqual(gauge.latestValue, 15000.0)
        XCTAssertEqual(gauge.definitionRevision, 3)
    }

    /// `analyze(sessions:)` が複数セッション間の大空白を除外してギャップ評価し、後方互換を保つことを検証します。
    ///
    /// 責務: 数時間のセッション間空白があっても `medianGapSeconds` と `samplingNote` がセッション内実測間隔を維持することを確認します。
    func testAnalyzeSessionsIgnoresInterSessionGapsAndMaintainsBackwardCompatibility() throws {
        let fuelReq = OBDPIDRequest(service: 0x01, pid: 0x5E)
        let session1 = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: fuelReq, value: 2.0),
            makeSample(sequence: 2, offsetSeconds: 1.0, request: fuelReq, value: 3.0)
        ]
        let session2 = [
            makeSample(sequence: 3, offsetSeconds: 10_800.0, request: fuelReq, value: 4.0),
            makeSample(sequence: 4, offsetSeconds: 10_801.0, request: fuelReq, value: 5.0)
        ]

        XCTAssertFalse(policy.analyze(sessions: []).hasAnyObservedData)
        let multi = policy.analyze(sessions: [session1, session2])
        let fuel = try XCTUnwrap(multi.engineFuelRate)
        XCTAssertEqual(fuel.sampleCount, 4)
        XCTAssertEqual(fuel.minValue, 2.0, accuracy: 1e-9)
        XCTAssertEqual(fuel.maxValue, 5.0, accuracy: 1e-9)
        XCTAssertEqual(fuel.latestValue ?? -1, 5.0, accuracy: 1e-9)
        XCTAssertEqual(fuel.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertTrue(fuel.evidence.limitations.contains(where: { $0.contains("約 1.0 秒") }))
        XCTAssertEqual(policy.analyze(samples: session1), policy.analyze(sessions: [session1]))
    }
}
