import Foundation
import XCTest
@testable import ZD8Domain

/// `EngineCylinderRoughnessDiagnosticsPolicy` の気筒別ラフネス・失火カウンタ・P0 境界を検証します。
final class EngineCylinderRoughnessDiagnosticsPolicyTests: XCTestCase {
    private let policy = EngineCylinderRoughnessDiagnosticsPolicy()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 5_100_000)

    /// テスト用の観測サンプルを生成します。
    ///
    /// 責務: `SessionTelemetrySampleInput` を指定属性で簡潔に構築します。
    private func makeSample(
        sequence: Int64,
        offsetSeconds: TimeInterval,
        request: OBDPIDRequest,
        value: Double?,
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
        nameKey: String = "obd.pid.roughness.test",
        unit: String = "count",
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        revision: Int = 4,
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
            masterSource: .cloudkitPublic,
            sourceURI: "https://example.invalid/pid",
            revision: revision,
            originKind: originKind
        )
    }

    /// 空入力時の 0 件非ゼロ化防御・負数クランプ・未観測検索を検証します。
    ///
    /// 責務: サンプル 0 件時にラフネス・失火の全項目が `nil`/空配列となり、負の件数・増分が 0 へ正規化されることを確認します。
    func testEmptySamplesAndNegativeClampingAndLookup() {
        let result = policy.analyze(samples: [])
        XCTAssertFalse(result.hasAnyObservedData)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 0)
        XCTAssertTrue(result.roughness.cylinders.isEmpty)
        XCTAssertNil(result.roughness.peakCylinder)
        XCTAssertNil(result.roughness.peakValue)
        XCTAssertNil(result.roughness.interCylinderMedianRange)
        XCTAssertNil(result.roughness.interCylinderMaximumRange)
        XCTAssertNil(result.roughness.interCylinderLatestRange)
        XCTAssertNil(result.roughness.evidence)
        XCTAssertNil(result.roughness.observation(for: .cylinder1))
        XCTAssertTrue(result.misfire.cylinders.isEmpty)
        XCTAssertNil(result.misfire.totalSessionIncrement)
        XCTAssertTrue(result.misfire.incrementedCylinders.isEmpty)
        XCTAssertTrue(result.misfire.occurredCylinders.isEmpty)
        XCTAssertNil(result.misfire.evidence)
        XCTAssertNil(result.misfire.observation(for: .cylinder4))

        let clampedMisfire = EngineCylinderRoughnessDiagnosticsPolicy.CylinderMisfireObservation(
            cylinder: .cylinder2, sampleCount: 1, initialValue: 0, latestValue: 0,
            minimumValue: 0, maximumValue: 0, sessionIncrement: -3, unit: "count",
            medianGapSeconds: nil, definitionRevision: nil, originKind: .officialAdmin,
            evidence: CalculationEvidenceDescriptor(title: "t", formulaExpression: "f", sampleCount: 1)
        )
        XCTAssertEqual(clampedMisfire.sessionIncrement, 0)
        XCTAssertFalse(clampedMisfire.hasMisfireOccurrence)

        let clampedResult = EngineCylinderRoughnessDiagnosticsPolicy.Result(
            roughness: result.roughness, misfire: result.misfire, excludedUnverifiedOrLocalCount: -6
        )
        XCTAssertEqual(clampedResult.excludedUnverifiedOrLocalCount, 0)
    }

    /// 気筒別ラフネス 1..4 の昇順整列・最大気筒・ばらつきレンジ・代表間隔を検証します。
    ///
    /// 責務: 逆順投入でも気筒 1〜4 昇順に整列され、最大値・タイブレーク・気筒間レンジ・代表補間限界が算出されることを確認します。
    func testRoughnessAllFourCylindersOrderingTiePeakAndRanges() throws {
        let req1 = OBDPIDRequest(service: 0x22, pid: 0x1101, header: 0x7E0)
        let req2 = OBDPIDRequest(service: 0x22, pid: 0x1102, header: 0x7E0)
        let req3 = OBDPIDRequest(service: 0x22, pid: 0x1103, header: 0x7E0)
        let req4 = OBDPIDRequest(service: 0x22, pid: 0x1104, header: 0x7E0)

        let samples: [SessionTelemetrySampleInput] = [
            // cyl4: [2, 6] (median=4, max=6, latest=6, gap=2.0s)
            makeSample(sequence: 1, offsetSeconds: 0.0, request: req4, value: 2.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl4.rawValue),
            makeSample(sequence: 2, offsetSeconds: 2.0, request: req4, value: 6.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl4.rawValue),
            // cyl2: [1, 9] (median=5, max=9, latest=9, gap=1.0s) -> peak タイ時は cyl2 が cyl3 より優先
            makeSample(sequence: 3, offsetSeconds: 0.0, request: req2, value: 1.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl2.rawValue),
            makeSample(sequence: 4, offsetSeconds: 1.0, request: req2, value: 9.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl2.rawValue),
            // cyl3: [3, 9] (median=6, max=9, latest=9, gap=1.0s)
            makeSample(sequence: 5, offsetSeconds: 0.0, request: req3, value: 3.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl3.rawValue),
            makeSample(sequence: 6, offsetSeconds: 1.0, request: req3, value: 9.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl3.rawValue),
            // cyl1: [1, 3] (median=2, max=3, latest=3, gap=0.5s)
            makeSample(sequence: 7, offsetSeconds: 0.0, request: req1, value: 1.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl1.rawValue),
            makeSample(sequence: 8, offsetSeconds: 0.5, request: req1, value: 3.0, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl1.rawValue)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertTrue(result.hasAnyObservedData)
        XCTAssertEqual(result.roughness.cylinders.map(\.cylinder), [.cylinder1, .cylinder2, .cylinder3, .cylinder4])
        XCTAssertEqual(result.roughness.cylinders.map(\.id), [1, 2, 3, 4])
        XCTAssertEqual(result.roughness.peakCylinder, .cylinder2)
        XCTAssertEqual(try XCTUnwrap(result.roughness.peakValue), 9.0, accuracy: 1e-9)
        // medians=[2, 5, 6, 4] -> range=4, maxes=[3, 9, 9, 6] -> range=6, latests=[3, 9, 9, 6] -> range=6
        XCTAssertEqual(try XCTUnwrap(result.roughness.interCylinderMedianRange), 4.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(result.roughness.interCylinderMaximumRange), 6.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(result.roughness.interCylinderLatestRange), 6.0, accuracy: 1e-9)
        XCTAssertEqual(result.roughness.observation(for: .cylinder3)?.median, 6.0)
        // gaps sorted=[0.5, 1.0, 1.0, 2.0] -> representative index 2 = 1.0s
        let summaryEvidence = try XCTUnwrap(result.roughness.evidence)
        XCTAssertEqual(summaryEvidence.title, "analysis.engine.roughness.summary.title")
        XCTAssertTrue(summaryEvidence.limitations.contains(where: { $0.contains("代表値 約 1.0 秒") }))
        XCTAssertTrue(summaryEvidence.limitations.contains(where: { $0.contains("良否断定を行うものではありません") }))
    }

    /// 1 気筒のみ観測時のレンジ `nil` 防御と 0.1 秒未満代表間隔注記を検証します。
    ///
    /// 責務: 2 気筒未満では気筒間レンジが `nil` となり、高速サンプリング時は `"代表値 0.1 秒未満"` が選ばれることを確認します。
    func testRoughnessSingleCylinderAndFastSamplingNote() throws {
        let req1 = OBDPIDRequest(service: 0x22, pid: 0x1111, header: 0x7E0)
        let samples = [
            makeSample(sequence: 1, offsetSeconds: 0.00, request: req1, value: 0.5, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl1.rawValue),
            makeSample(sequence: 2, offsetSeconds: 0.05, request: req1, value: 1.5, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl1.rawValue)
        ]

        let result = policy.analyze(samples: samples)
        XCTAssertEqual(result.roughness.cylinders.count, 1)
        XCTAssertEqual(result.roughness.peakCylinder, .cylinder1)
        XCTAssertEqual(result.roughness.peakValue, 1.5)
        XCTAssertNil(result.roughness.interCylinderMedianRange)
        XCTAssertNil(result.roughness.interCylinderMaximumRange)
        XCTAssertNil(result.roughness.interCylinderLatestRange)
        let summaryEvidence = try XCTUnwrap(result.roughness.evidence)
        XCTAssertTrue(summaryEvidence.limitations.contains(where: { $0.contains("代表値 0.1 秒未満") }))

        // 単一点時は medianGapSeconds == nil -> samplingNote なし
        let singlePoint = policy.analyze(samples: [samples[0]])
        XCTAssertNil(singlePoint.roughness.cylinders.first?.medianGapSeconds)
        XCTAssertEqual(singlePoint.roughness.evidence?.limitations.count, 1)
    }

    /// 気筒別失火カウンタ 1..4 の増分・リセット・最新値・発生気筒分類を検証します。
    ///
    /// 責務: 正増分総和（リセット対応）、増分 0 かつ最新値非ゼロの過去発生気筒識別、0 固定気筒除外を確認します。
    func testMisfireIncrementsResetLatestAndOccurredCylinders() throws {
        let req1 = OBDPIDRequest(service: 0x22, pid: 0x1121, header: 0x7E0)
        let req2 = OBDPIDRequest(service: 0x22, pid: 0x1122, header: 0x7E0)
        let req3 = OBDPIDRequest(service: 0x22, pid: 0x1123, header: 0x7E0)
        let req4 = OBDPIDRequest(service: 0x22, pid: 0x1124, header: 0x7E0)

        let samples: [SessionTelemetrySampleInput] = [
            // cyl1: [3, 5, 0, 2] -> increment = (5-3) + 0 + (2-0) = 4, latest = 2
            makeSample(sequence: 1, offsetSeconds: 0, request: req1, value: 3, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl1.rawValue),
            makeSample(sequence: 2, offsetSeconds: 1, request: req1, value: 5, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl1.rawValue),
            makeSample(sequence: 3, offsetSeconds: 2, request: req1, value: 0, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl1.rawValue),
            makeSample(sequence: 4, offsetSeconds: 3, request: req1, value: 2, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl1.rawValue),
            // cyl2: [4, 4] -> increment = 0, latest = 4 -> occurred のみ該当
            makeSample(sequence: 5, offsetSeconds: 0, request: req2, value: 4, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl2.rawValue),
            makeSample(sequence: 6, offsetSeconds: 1, request: req2, value: 4, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl2.rawValue),
            // cyl3: [0, 0] -> increment = 0, latest = 0 -> 未発生
            makeSample(sequence: 7, offsetSeconds: 0, request: req3, value: 0, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl3.rawValue),
            makeSample(sequence: 8, offsetSeconds: 1, request: req3, value: 0, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl3.rawValue),
            // cyl4: 単一サンプル [2] -> increment = 0, latest = 2 -> occurred のみ該当
            makeSample(sequence: 9, offsetSeconds: 0, request: req4, value: 2, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl4.rawValue)
        ]

        let result = policy.analyze(samples: samples)
        let cyl1 = try XCTUnwrap(result.misfire.observation(for: .cylinder1))
        XCTAssertEqual(cyl1.id, 1)
        XCTAssertEqual(cyl1.initialValue, 3)
        XCTAssertEqual(cyl1.latestValue, 2)
        XCTAssertEqual(cyl1.minimumValue, 0)
        XCTAssertEqual(cyl1.maximumValue, 5)
        XCTAssertEqual(cyl1.sessionIncrement, 4)
        XCTAssertTrue(cyl1.hasMisfireOccurrence)

        let cyl3 = try XCTUnwrap(result.misfire.observation(for: .cylinder3))
        XCTAssertFalse(cyl3.hasMisfireOccurrence)

        XCTAssertEqual(result.misfire.totalSessionIncrement, 4)
        XCTAssertEqual(result.misfire.incrementedCylinders, [.cylinder1])
        XCTAssertEqual(result.misfire.occurredCylinders, [.cylinder1, .cylinder2, .cylinder4])
        let summaryEvidence = try XCTUnwrap(result.misfire.evidence)
        XCTAssertEqual(summaryEvidence.title, "analysis.engine.misfire.summary.title")
        XCTAssertTrue(summaryEvidence.limitations.contains(where: { $0.contains("良否断定を行うものではありません") }))
    }

    /// 対象 PID 先決計上・P0 境界除外・非有限/範囲外除外・定義側キー解決を検証します。
    ///
    /// 責務: 対象外 PID が除外件数へ混入せず、対象 PID の不適格データのみが確実に除外されることを確認します。
    func testP0TargetFirstExclusionAndDefinitionFallback() throws {
        let roughReq = OBDPIDRequest(service: 0x22, pid: 0x1131, header: 0x7E0)
        let misfireReq = OBDPIDRequest(service: 0x22, pid: 0x1132, header: 0x7E0)
        let otherReq = OBDPIDRequest(service: 0x01, pid: 0x0C)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            roughReq: makeDefinition(
                request: roughReq, canonicalMetricKey: CanonicalMetricKey.cylinderRoughnessCyl2.rawValue,
                unit: "rad/s", minimumValue: 0.0, maximumValue: 100.0, revision: 9, originKind: .communityApproved
            ),
            misfireReq: makeDefinition(
                request: misfireReq, canonicalMetricKey: CanonicalMetricKey.misfireCountCyl2.rawValue,
                isDeprecated: true
            ),
            otherReq: makeDefinition(
                request: otherReq, canonicalMetricKey: CanonicalMetricKey.engineSpeed.rawValue,
                verificationStatus: .experimental, originKind: .localCustom
            )
        ]

        let samples: [SessionTelemetrySampleInput] = [
            makeSample(
                sequence: 1, offsetSeconds: 0, request: otherReq, value: 800,
                canonicalMetricKey: CanonicalMetricKey.engineSpeed.rawValue,
                verificationStatus: .experimental, originKind: .localCustom
            ),
            makeSample(sequence: 2, offsetSeconds: 0, request: roughReq, value: 5.0, verificationStatus: .experimental),
            makeSample(sequence: 3, offsetSeconds: 0, request: roughReq, value: 6.0, originKind: .localCustom),
            makeSample(sequence: 4, offsetSeconds: 0, request: misfireReq, value: 1.0),
            makeSample(sequence: 5, offsetSeconds: 1, request: roughReq, value: .nan),
            makeSample(sequence: 6, offsetSeconds: 1, request: roughReq, value: -1.0),
            makeSample(sequence: 7, offsetSeconds: 1, request: roughReq, value: 150.0),
            makeSample(sequence: 8, offsetSeconds: 2, request: roughReq, value: 4.5)
        ]

        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)
        XCTAssertEqual(result.excludedUnverifiedOrLocalCount, 3)
        let cyl2 = try XCTUnwrap(result.roughness.observation(for: .cylinder2))
        XCTAssertEqual(cyl2.sampleCount, 1)
        XCTAssertEqual(cyl2.latestValue, 4.5)
        XCTAssertEqual(cyl2.unit, "rad/s")
        XCTAssertEqual(cyl2.definitionRevision, 9)
        XCTAssertEqual(cyl2.originKind, .communityApproved)
        XCTAssertTrue(result.misfire.cylinders.isEmpty)
    }

    /// `analyze(sessions:)` がセッション跨ぎ失火カウンタ増分の誤加算とセッション間ギャップ汚染を防ぐことを検証します。
    ///
    /// 責務: 別セッションの初期カウンタ値が前セッション末より大きくても増分に合算せず、1.0 秒間隔の注記を維持することを確認します。
    func testAnalyzeSessionsPreventsCrossSessionMisfireAccumulationAndGapPollution() throws {
        let roughReq = OBDPIDRequest(service: 0x22, pid: 0x1141, header: 0x7E0)
        let misfireReq = OBDPIDRequest(service: 0x22, pid: 0x1142, header: 0x7E0)
        let roughKey = CanonicalMetricKey.cylinderRoughnessCyl1.rawValue
        let misfireKey = CanonicalMetricKey.misfireCountCyl1.rawValue

        let session1 = [
            makeSample(sequence: 1, offsetSeconds: 0.0, request: roughReq, value: 1.0, canonicalMetricKey: roughKey),
            makeSample(sequence: 2, offsetSeconds: 1.0, request: roughReq, value: 3.0, canonicalMetricKey: roughKey),
            makeSample(sequence: 3, offsetSeconds: 0.0, request: misfireReq, value: 2.0, canonicalMetricKey: misfireKey),
            makeSample(sequence: 4, offsetSeconds: 1.0, request: misfireReq, value: 5.0, canonicalMetricKey: misfireKey)
        ]
        // 3時間後の別セッション: 失火カウンタは 10 -> 12（セッション内増分 2 のみ、前セッション末 5 からの +5 は加算しない）
        let session2 = [
            makeSample(sequence: 5, offsetSeconds: 10_800.0, request: roughReq, value: 2.0, canonicalMetricKey: roughKey),
            makeSample(sequence: 6, offsetSeconds: 10_801.0, request: roughReq, value: 4.0, canonicalMetricKey: roughKey),
            makeSample(sequence: 7, offsetSeconds: 10_800.0, request: misfireReq, value: 10.0, canonicalMetricKey: misfireKey),
            makeSample(sequence: 8, offsetSeconds: 10_801.0, request: misfireReq, value: 12.0, canonicalMetricKey: misfireKey)
        ]

        let emptyResult = policy.analyze(sessions: [])
        XCTAssertFalse(emptyResult.hasAnyObservedData)

        let multiResult = policy.analyze(sessions: [session1, session2])
        let cyl1Misfire = try XCTUnwrap(multiResult.misfire.observation(for: .cylinder1))
        XCTAssertEqual(cyl1Misfire.sessionIncrement, 5.0, accuracy: 1e-9)
        XCTAssertEqual(cyl1Misfire.latestValue, 12.0, accuracy: 1e-9)
        XCTAssertEqual(cyl1Misfire.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(multiResult.misfire.totalSessionIncrement), 5.0, accuracy: 1e-9)
        XCTAssertTrue(cyl1Misfire.evidence.limitations.contains(where: { $0.contains("約 1.0 秒") }))

        let cyl1Roughness = try XCTUnwrap(multiResult.roughness.observation(for: .cylinder1))
        XCTAssertEqual(cyl1Roughness.sampleCount, 4)
        XCTAssertEqual(cyl1Roughness.medianGapSeconds ?? -1, 1.0, accuracy: 1e-9)
        XCTAssertTrue(cyl1Roughness.evidence.limitations.contains(where: { $0.contains("約 1.0 秒") }))

        // 単一配列の analyze(samples:) は analyze(sessions: [samples]) と一致する（後方互換）
        XCTAssertEqual(policy.analyze(samples: session1), policy.analyze(sessions: [session1]))
    }
}
