import Foundation
import XCTest
@testable import ZD8Domain

/// `ThermalExtendedDiagnosticsPolicy` の拡張 5 指標集計・除外規則・適応間隔注記・安全表現を検証します。
final class ThermalExtendedDiagnosticsPolicyTests: XCTestCase {
    private let policy = ThermalExtendedDiagnosticsPolicy()
    private let safetyValidator = SessionAnalysisSafetyValidator()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 4_000_000)

    /// 安定した UUID から `ConnectionSessionID` を生成します。
    ///
    /// 責務: セッションソート順の決定性検証に用いる再現可能な識別子を作成します。
    private func makeSessionID(_ suffix: Int) -> ConnectionSessionID {
        let formatted = String(format: "00000000-0000-0000-0000-%012d", suffix)
        return ConnectionSessionID(rawValue: UUID(uuidString: formatted)!)
    }

    /// テスト用の `SessionTelemetrySampleInput` を組み立てます。
    ///
    /// 責務: 既定値を備えたサンプル入力を生成し、各境界条件テストの記述を簡潔にします。
    private func makeSample(
        seq: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
        canonicalKey: String? = nil,
        unit: String? = nil,
        nameKey: String? = nil,
        min: Double? = nil,
        max: Double? = nil,
        status: OBDPIDVerificationStatus = .verified,
        origin: OBDPIDOriginKind = .officialAdmin,
        isDecodable: Bool = true
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offsetSeconds),
            request: request,
            nameKey: nameKey,
            value: value,
            unit: unit,
            minimumValue: min,
            maximumValue: max,
            canonicalMetricKey: canonicalKey,
            verificationStatus: status,
            isDecodable: isDecodable,
            originKind: origin
        )
    }

    /// テスト用の `OBDPIDDefinition` を組み立てます。
    ///
    /// 責務: 定義辞書経由のキー・単位・値域・由来検証に用いる定義モデルを生成します。
    private func makeDefinition(
        request: OBDPIDRequest,
        nameKey: String,
        unit: String = "°C",
        canonicalKey: String? = nil,
        min: Double? = nil,
        max: Double? = nil,
        status: OBDPIDVerificationStatus = .verified,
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
            minimumValue: min,
            maximumValue: max,
            verificationStatus: status,
            masterSource: masterSource,
            sourceURI: "https://example.invalid/obd",
            revision: revision,
            originKind: origin
        )
    }

    /// 対象 5 指標すべての正常統計・`MetricKind` メタデータ・`evidence`・安全表現を検証します。
    ///
    /// 責務: 触媒B1S1・MT/デフ油温・IC出口・DPF・冷却ファンの統計値、決定論的整列、算出根拠、禁止語非混入を確認します。
    func testFiveExtendedMetricsStatisticsEvidenceAndSafetyExpression() throws {
        let catReq = OBDPIDRequest(service: 0x01, pid: 0x3C)
        let mtReq = OBDPIDRequest(service: 0x22, pid: 0x1101, header: 0x7E0)
        let icReq = OBDPIDRequest(service: 0x22, pid: 0x1102, header: 0x7E0)
        let dpfReq = OBDPIDRequest(service: 0x01, pid: 0x7C)
        let fanReq = OBDPIDRequest(service: 0x22, pid: 0x1103, header: 0x7E0)

        let samples: [SessionTelemetrySampleInput] = [
            makeSample(seq: 2, offsetSeconds: 20, request: catReq, value: 700, unit: "°C"),
            makeSample(seq: 1, offsetSeconds: 0, request: catReq, value: 500, unit: "°C"),
            makeSample(seq: 3, offsetSeconds: 10, request: catReq, value: 600, unit: "°C"),
            makeSample(seq: 4, offsetSeconds: 0, request: mtReq, value: 82, canonicalKey: "mt_differential_oil_temperature", unit: "°C"),
            makeSample(seq: 5, offsetSeconds: 30, request: mtReq, value: 94, canonicalKey: "mt_differential_oil_temperature", unit: "°C"),
            makeSample(seq: 6, offsetSeconds: 0, request: icReq, value: 38, canonicalKey: "intercooler_outlet_temperature", unit: nil),
            makeSample(seq: 7, offsetSeconds: 5, request: dpfReq, value: 420, unit: "°C"),
            makeSample(seq: 8, offsetSeconds: 0, request: fanReq, value: 45, canonicalKey: "cooling_fan_duty", unit: "%", nameKey: "sample.fan.name"),
            makeSample(seq: 9, offsetSeconds: 15, request: fanReq, value: 85, canonicalKey: "cooling_fan_duty", unit: "%")
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertEqual(result.analyzedSessionCount, 1)
        XCTAssertFalse(result.isEmpty)
        XCTAssertEqual(result.observations.count, 5)
        XCTAssertEqual(result.observations.map(\.kind), ThermalExtendedDiagnosticsPolicy.MetricKind.allCases)

        let cat = try XCTUnwrap(result.catalystTemperatureB1S1)
        XCTAssertEqual(cat.id, "catalyst_temperature_b1s1")
        XCTAssertEqual(cat.titleKey, "analysis.thermal.extended.catalyst_temp_b1s1.title")
        XCTAssertEqual(cat.unit, "°C")
        XCTAssertEqual(cat.sampleCount, 3)
        XCTAssertEqual(cat.minValue, 500, accuracy: 1e-9)
        XCTAssertEqual(cat.medianValue, 600, accuracy: 1e-9)
        XCTAssertEqual(cat.p95Value, 690, accuracy: 1e-9)
        XCTAssertEqual(cat.maxValue, 700, accuracy: 1e-9)
        XCTAssertEqual(cat.latestValue ?? -1, 700, accuracy: 1e-9)
        XCTAssertEqual(cat.medianGapSeconds ?? -1, 10, accuracy: 1e-9)
        XCTAssertEqual(cat.samplingNote, "実測中央サンプリング間隔 約 10.0 秒に基づく補間限界あり")
        XCTAssertEqual(cat.evidence.usedPIDs.map(\.label), ["obd.pid.01.3C.name"])

        let fan = try XCTUnwrap(result.coolingFanDuty)
        XCTAssertEqual(fan.kind.expectedUnit, "%")
        XCTAssertEqual(fan.unit, "%")
        XCTAssertEqual(fan.minValue, 45, accuracy: 1e-9)
        XCTAssertEqual(fan.maxValue, 85, accuracy: 1e-9)
        XCTAssertEqual(fan.evidence.usedPIDs.map(\.label), ["sample.fan.name"])

        XCTAssertEqual(result.mtDifferentialOilTemperature?.medianValue ?? -1, 88, accuracy: 1e-9)
        XCTAssertEqual(result.mtDifferentialOilTemperature?.titleKey, "analysis.thermal.extended.mt_diff_oil_temp.title")
        XCTAssertEqual(result.mtDifferentialOilTemperature?.kind.expectedUnit, "°C")
        XCTAssertEqual(result.intercoolerOutletTemperature?.sampleCount, 1)
        XCTAssertEqual(result.intercoolerOutletTemperature?.titleKey, "analysis.thermal.extended.intercooler_outlet_temp.title")
        XCTAssertEqual(result.intercoolerOutletTemperature?.unit, "°C")
        XCTAssertNil(result.intercoolerOutletTemperature?.medianGapSeconds)
        XCTAssertEqual(result.dieselParticulateFilterTemperature?.latestValue ?? -1, 420, accuracy: 1e-9)
        XCTAssertEqual(result.dieselParticulateFilterTemperature?.titleKey, "analysis.thermal.extended.dpf_temp.title")
        XCTAssertEqual(fan.titleKey, "analysis.thermal.extended.cooling_fan_duty.title")

        for obs in result.observations {
            XCTAssertTrue(obs.evidence.usedWeatherMetrics.isEmpty)
            XCTAssertTrue(obs.evidence.referenceThresholds.isEmpty)
            XCTAssertEqual(obs.evidence.sampleCount, obs.sampleCount)
            XCTAssertTrue(obs.evidence.formulaExpression.contains("n = \(obs.sampleCount)"))
            let texts = [obs.evidence.title, obs.evidence.formulaExpression]
                + obs.evidence.extractionConditions
                + obs.evidence.limitations
                + (obs.samplingNote.map { [$0] } ?? [])
            XCTAssertEqual(safetyValidator.validateAll(texts), .valid)
        }
    }

    /// `atFluidTemperature` と旧 `0x21/0x17`（ヘッダー有無問わず）が一切含まれないことを検証します。
    ///
    /// 責務: 駆動・ミッション系統正本の AT 油温指標がキー指定・定義指定・旧要求のいずれでも完全に除外されることを保証します。
    func testExcludesATFluidTemperatureAndLegacy2117WithOrWithoutHeader() throws {
        let legacyNoHeader = OBDPIDRequest(service: 0x21, pid: 0x17)
        let legacyWithHeader = OBDPIDRequest(service: 0x21, pid: 0x17, header: 0x7E1)
        let extATFSampleKey = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let extATFDefKey = OBDPIDRequest(service: 0x22, pid: 0x10D3, header: 0x7A3)
        let validMTReq = OBDPIDRequest(service: 0x22, pid: 0x1105, header: 0x7E0)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            extATFDefKey: makeDefinition(request: extATFDefKey, nameKey: "obd.atf.def", canonicalKey: "at_fluid_temperature"),
            legacyWithHeader: makeDefinition(
                request: legacyWithHeader,
                nameKey: "obd.legacy.atf",
                canonicalKey: "mt_differential_oil_temperature"
            )
        ]

        let onlyExcluded = [
            makeSample(seq: 1, offsetSeconds: 0, request: legacyNoHeader, value: 95, canonicalKey: "at_fluid_temperature"),
            makeSample(seq: 2, offsetSeconds: 5, request: legacyNoHeader, value: 98, canonicalKey: "mt_differential_oil_temperature"),
            makeSample(seq: 3, offsetSeconds: 10, request: legacyWithHeader, value: 101, canonicalKey: "cooling_fan_duty"),
            makeSample(seq: 4, offsetSeconds: 15, request: extATFSampleKey, value: 110, canonicalKey: "  at_fluid_temperature "),
            makeSample(seq: 5, offsetSeconds: 20, request: extATFDefKey, value: 115, canonicalKey: nil)
        ]
        let emptyResult = policy.analyze(samples: onlyExcluded, resolvedDefinitions: definitions)
        XCTAssertTrue(emptyResult.isEmpty)
        XCTAssertNil(emptyResult.mtDifferentialOilTemperature)
        XCTAssertNil(emptyResult.coolingFanDuty)

        let mixedResult = policy.analyze(
            samples: onlyExcluded + [
                makeSample(seq: 6, offsetSeconds: 25, request: validMTReq, value: 78, canonicalKey: "mt_differential_oil_temperature")
            ],
            resolvedDefinitions: definitions
        )
        XCTAssertEqual(mixedResult.observations.count, 1)
        let mtObs = try XCTUnwrap(mixedResult.mtDifferentialOilTemperature)
        XCTAssertEqual(mtObs.sampleCount, 1)
        XCTAssertEqual(mtObs.latestValue ?? -1, 78, accuracy: 1e-9)
        XCTAssertEqual(mtObs.evidence.usedPIDs.map(\.request), [validMTReq])
    }

    /// `.experimental`・`.localCustom`・未デコード・非有限値・値域外が除外されることを検証します。
    ///
    /// 責務: サンプル側および解決済み定義側の不適格条件で二重に遮断し、`.communityApproved` 等の適格値のみ残すことを確認します。
    func testExcludesExperimentalLocalCustomNonFiniteUndecodableAndOutOfBounds() throws {
        let reqSampleValid = OBDPIDRequest(service: 0x22, pid: 0x1201, header: 0x7E0)
        let reqDefExp = OBDPIDRequest(service: 0x22, pid: 0x1202, header: 0x7E0)
        let reqDefLocal = OBDPIDRequest(service: 0x22, pid: 0x1203, header: 0x7E0)
        let reqDefBounds = OBDPIDRequest(service: 0x22, pid: 0x1204, header: 0x7E0)
        let reqUnknownKey = OBDPIDRequest(service: 0x01, pid: 0x05)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            reqDefExp: makeDefinition(request: reqDefExp, nameKey: "def.exp", canonicalKey: "cooling_fan_duty", status: .experimental),
            reqDefLocal: makeDefinition(request: reqDefLocal, nameKey: "def.local", canonicalKey: "cooling_fan_duty", origin: .localCustom),
            reqDefBounds: makeDefinition(request: reqDefBounds, nameKey: "def.bounds", canonicalKey: "cooling_fan_duty", min: 0, max: 100)
        ]

        let samples: [SessionTelemetrySampleInput] = [
            makeSample(seq: 1, offsetSeconds: 0, request: reqSampleValid, value: 50, canonicalKey: "cooling_fan_duty", status: .experimental),
            makeSample(seq: 2, offsetSeconds: 1, request: reqSampleValid, value: 50, canonicalKey: "cooling_fan_duty", origin: .localCustom),
            makeSample(seq: 3, offsetSeconds: 2, request: reqSampleValid, value: 50, canonicalKey: "cooling_fan_duty", isDecodable: false),
            makeSample(seq: 4, offsetSeconds: 3, request: reqSampleValid, value: nil, canonicalKey: "cooling_fan_duty"),
            makeSample(seq: 5, offsetSeconds: 4, request: reqSampleValid, value: .nan, canonicalKey: "cooling_fan_duty"),
            makeSample(seq: 6, offsetSeconds: 5, request: reqSampleValid, value: .infinity, canonicalKey: "cooling_fan_duty"),
            SessionTelemetrySampleInput(
                sequence: 7, observedAt: Date(timeIntervalSinceReferenceDate: .nan),
                request: reqSampleValid, value: 50, canonicalMetricKey: "cooling_fan_duty"
            ),
            makeSample(seq: 8, offsetSeconds: 8, request: reqSampleValid, value: -1, canonicalKey: "cooling_fan_duty", min: 0, max: 100),
            makeSample(seq: 9, offsetSeconds: 9, request: reqSampleValid, value: 101, canonicalKey: "cooling_fan_duty", min: 0, max: 100),
            makeSample(seq: 10, offsetSeconds: 10, request: reqDefExp, value: 60, canonicalKey: "cooling_fan_duty"),
            makeSample(seq: 11, offsetSeconds: 11, request: reqDefLocal, value: 60, canonicalKey: "cooling_fan_duty"),
            makeSample(seq: 12, offsetSeconds: 12, request: reqDefBounds, value: -0.1),
            makeSample(seq: 13, offsetSeconds: 13, request: reqDefBounds, value: 100.1),
            makeSample(seq: 14, offsetSeconds: 14, request: reqUnknownKey, value: 90, canonicalKey: "engine_coolant_temperature"),
            makeSample(
                seq: 15, offsetSeconds: 15, request: reqSampleValid, value: 0,
                canonicalKey: "cooling_fan_duty", min: 0, max: 100, origin: .communityApproved
            ),
            makeSample(
                seq: 16, offsetSeconds: 20, request: reqDefBounds, value: 100,
                min: .nan, max: .infinity, origin: .communityApproved
            )
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)
        XCTAssertEqual(result.observations.count, 1)
        let fan = try XCTUnwrap(result.coolingFanDuty)
        XCTAssertEqual(fan.sampleCount, 2)
        XCTAssertEqual(fan.minValue, 0, accuracy: 1e-9)
        XCTAssertEqual(fan.maxValue, 100, accuracy: 1e-9)
        XCTAssertEqual(fan.latestValue ?? -1, 100, accuracy: 1e-9)
    }

    /// 0 件時 `nil`（0 に潰さない）、境界クランプ、複数セッション時の `.slowThermalOrState` 中央間隔選択を検証します。
    ///
    /// 責務: 空入力での `nil` 保証、セッション間空白非混入と保守的中間間隔採用、単位・PIDラベル解決優先順位を確認します。
    func testZeroSamplesReturnNilAndMultiSessionSlowGapAndMetadataResolution() throws {
        let emptySessions = policy.analyze(sessions: [])
        XCTAssertEqual(emptySessions.analyzedSessionCount, 0)
        XCTAssertTrue(emptySessions.isEmpty)
        XCTAssertNil(emptySessions.catalystTemperatureB1S1)
        XCTAssertNil(emptySessions.mtDifferentialOilTemperature)
        XCTAssertNil(emptySessions.intercoolerOutletTemperature)
        XCTAssertNil(emptySessions.dieselParticulateFilterTemperature)
        XCTAssertNil(emptySessions.coolingFanDuty)

        let emptySamples = policy.analyze(samples: [])
        XCTAssertEqual(emptySamples.analyzedSessionCount, 1)
        XCTAssertTrue(emptySamples.isEmpty)

        let clampedObs = ThermalExtendedDiagnosticsPolicy.MetricObservation(
            kind: .coolingFanDuty, canonicalMetricKey: .coolingFanDuty, titleKey: "t", unit: "%",
            sampleCount: -5, minValue: 0, medianValue: 0, p95Value: 0, maxValue: 0,
            latestValue: nil, medianGapSeconds: nil, samplingNote: nil,
            evidence: CalculationEvidenceDescriptor(
                title: "t", usedPIDs: [], usedWeatherMetrics: [], extractionConditions: [],
                formulaExpression: "f", referenceThresholds: [], sampleCount: 0, limitations: []
            )
        )
        XCTAssertEqual(clampedObs.sampleCount, 0)
        let clampedResult = ThermalExtendedDiagnosticsPolicy.Result(
            analyzedSessionCount: -3, catalystTemperatureB1S1: nil, mtDifferentialOilTemperature: nil,
            intercoolerOutletTemperature: nil, dieselParticulateFilterTemperature: nil, coolingFanDuty: nil
        )
        XCTAssertEqual(clampedResult.analyzedSessionCount, 0)

        let req8Bit = OBDPIDRequest(service: 0x01, pid: 0x7C)
        let req16Bit = OBDPIDRequest(service: 0x22, pid: 0x130A, header: 0x7E0)
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            req8Bit: makeDefinition(
                request: req8Bit, nameKey: "def.dpf.name", unit: "°C",
                canonicalKey: "diesel_particulate_filter_temperature", masterSource: .cloudkitPublic, revision: 5
            )
        ]

        let sessionLateSlow = ThermalManagementSessionInput(
            sessionID: makeSessionID(2), startedAt: baseDate.addingTimeInterval(3600),
            samples: [
                makeSample(seq: 1, offsetSeconds: 3600, request: req16Bit, value: 310, canonicalKey: "diesel_particulate_filter_temperature", nameKey: " "),
                makeSample(seq: 2, offsetSeconds: 3640, request: req16Bit, value: 350, canonicalKey: "diesel_particulate_filter_temperature")
            ]
        )
        let sessionEarlyFast = ThermalManagementSessionInput(
            sessionID: nil, startedAt: baseDate,
            samples: [
                makeSample(seq: 1, offsetSeconds: 0.0, request: req8Bit, value: 280),
                makeSample(seq: 2, offsetSeconds: 0.05, request: req8Bit, value: 290)
            ]
        )
        let sessionTie = ThermalManagementSessionInput(
            sessionID: makeSessionID(1), startedAt: baseDate,
            samples: [
                makeSample(seq: 1, offsetSeconds: 0.0, request: req16Bit, value: 270, canonicalKey: "diesel_particulate_filter_temperature", unit: "  ")
            ]
        )

        let multi = policy.analyze(sessions: [sessionLateSlow, sessionEarlyFast, sessionTie], resolvedDefinitions: definitions)
        XCTAssertEqual(multi.analyzedSessionCount, 3)
        let dpf = try XCTUnwrap(multi.dieselParticulateFilterTemperature)
        XCTAssertEqual(dpf.sampleCount, 5)
        XCTAssertEqual(dpf.unit, "°C")
        XCTAssertEqual(dpf.medianGapSeconds ?? -1, 40.0, accuracy: 1e-9)
        XCTAssertEqual(dpf.samplingNote, "実測中央サンプリング間隔 約 40.0 秒に基づく補間限界あり")
        XCTAssertEqual(dpf.evidence.usedPIDs.map(\.request), [req8Bit, req16Bit])
        XCTAssertEqual(dpf.evidence.usedPIDs.map(\.label), ["def.dpf.name", "obd.pid.22.130A.name"])
        XCTAssertEqual(dpf.evidence.usedPIDs.first?.definitionRevision, 5)
        XCTAssertEqual(dpf.evidence.usedPIDs.first?.masterSource, .cloudkitPublic)

        // 0.1秒未満のみのセッションは専用注記になること
        let sub100ms = policy.analyze(sessions: [sessionEarlyFast], resolvedDefinitions: definitions)
        XCTAssertEqual(
            sub100ms.dieselParticulateFilterTemperature?.samplingNote,
            "実測中央サンプリング間隔 0.1 秒未満に基づく補間限界あり"
        )
    }
}
