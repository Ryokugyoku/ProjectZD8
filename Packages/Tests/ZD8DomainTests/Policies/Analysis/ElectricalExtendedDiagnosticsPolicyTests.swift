import Foundation
import XCTest
@testable import ZD8Domain

/// `ElectricalExtendedDiagnosticsPolicy` の電装拡張 5 指標・適応ギャップ・除外条件・安全表現を検証します。
final class ElectricalExtendedDiagnosticsPolicyTests: XCTestCase {
    private let policy = ElectricalExtendedDiagnosticsPolicy()
    private let validator = SessionAnalysisSafetyValidator()
    private let baseDate = Date(timeIntervalSinceReferenceDate: 5_000_000)

    private let currentPID = OBDPIDRequest(service: 0x22, pid: 0x10B1, header: 0x7E0)
    private let batteryTempPID = OBDPIDRequest(service: 0x22, pid: 0x10B2, header: 0x7E0)
    private let socPID = OBDPIDRequest(service: 0x22, pid: 0x10B3, header: 0x7E0)
    private let dutyPID = OBDPIDRequest(service: 0x22, pid: 0x10B4, header: 0x7E0)
    private let stdOdoPID = OBDPIDRequest(service: 0x01, pid: 0xA6)
    private let extOdoPID = OBDPIDRequest(service: 0x22, pid: 0x10E5)
    private let headerOdoPID = OBDPIDRequest(service: 0x22, pid: 0x10E5, header: 0x7A2)

    /// テスト用の `SessionTelemetrySampleInput` を生成します。
    ///
    /// 責務: 基準時刻からの経過秒と検証・定義属性を指定した観察入力を構築します。
    private func makeSample(
        _ sequence: Int64,
        offset: TimeInterval,
        request: OBDPIDRequest,
        nameKey: String? = nil,
        value: Double?,
        unit: String? = nil,
        minVal: Double? = nil,
        maxVal: Double? = nil,
        canonicalKey: String? = nil,
        status: OBDPIDVerificationStatus = .verified,
        isDecodable: Bool = true,
        origin: OBDPIDOriginKind = .officialAdmin
    ) -> SessionTelemetrySampleInput {
        SessionTelemetrySampleInput(
            sequence: sequence,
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
    /// 責務: 検証状態・廃止フラグ・データ元・許容範囲を指定した PID 定義を構築します。
    private func makeDefinition(
        request: OBDPIDRequest,
        canonicalKey: String? = nil,
        nameKey: String = "obd.pid.test.name",
        unit: String = "",
        minVal: Double? = nil,
        maxVal: Double? = nil,
        status: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        masterSource: OBDPIDMasterSource = .bundled,
        revision: Int = 1,
        origin: OBDPIDOriginKind = .officialAdmin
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

    /// 解析結果内の全表示テキストを収集します。
    ///
    /// 責務: 算出根拠や注記の安全表現検証向けに文字列を重複なく抽出します。
    private func collectTexts(from result: ElectricalExtendedDiagnosticsResult) -> [String] {
        var texts: [String] = []
        let summaries = [result.batteryCurrent, result.batteryTemperature, result.batterySOC, result.alternatorDuty].compactMap { $0 }
        for summary in summaries {
            if let note = summary.samplingNote { texts.append(note) }
            texts.append(summary.evidence.title)
            texts.append(summary.evidence.formulaExpression)
            texts.append(contentsOf: summary.evidence.extractionConditions)
            texts.append(contentsOf: summary.evidence.limitations)
        }
        if let odo = result.odometer {
            if let note = odo.samplingNote { texts.append(note) }
            texts.append(odo.evidence.title)
            texts.append(odo.evidence.formulaExpression)
            texts.append(contentsOf: odo.evidence.extractionConditions)
            texts.append(contentsOf: odo.evidence.limitations)
        }
        return texts
    }

    /// 空入力および対象外キーのみの入力で全指標 `nil` となることを検証します。
    ///
    /// 責務: 0 件時および他系統キー・非対象 PID が誤計上や 0 埋めされず無視されることを確認します。
    func testEmptyAndUnrelatedSamplesReturnAllNil() {
        let empty = policy.analyze(samples: [])
        XCTAssertFalse(empty.hasAnyObservation)
        XCTAssertEqual(empty.observedMetricCount, 0)
        XCTAssertNil(empty.batteryCurrent)
        XCTAssertNil(empty.batteryTemperature)
        XCTAssertNil(empty.batterySOC)
        XCTAssertNil(empty.alternatorDuty)
        XCTAssertNil(empty.odometer)
        XCTAssertEqual(empty.excludedUnverifiedOrLocalCustomCount, 0)
        XCTAssertEqual(empty.excludedOutOfRangeOrNonFiniteCount, 0)

        let rpmPID = OBDPIDRequest(service: 0x01, pid: 0x0C)
        let unrelated = ElectricalExtendedDiagnosticsPolicy.analyze(samples: [
            makeSample(1, offset: 0, request: rpmPID, value: 2500, canonicalKey: CanonicalMetricKey.engineSpeed.rawValue),
            makeSample(2, offset: 5, request: rpmPID, value: 1200, canonicalKey: "unknown_metric_key"),
            makeSample(3, offset: 10, request: rpmPID, value: 900, canonicalKey: nil),
            makeSample(4, offset: 15, request: stdOdoPID, value: 1000, canonicalKey: CanonicalMetricKey.engineSpeed.rawValue)
        ])
        XCTAssertFalse(unrelated.hasAnyObservation)
        XCTAssertEqual(unrelated.observedMetricCount, 0)
        XCTAssertEqual(unrelated.excludedUnverifiedOrLocalCustomCount, 0)
        XCTAssertEqual(unrelated.excludedOutOfRangeOrNonFiniteCount, 0)
    }

    /// スカラー 4 指標（電流・温度・SOC・オルタネーターデューティ）の正常統計と `evidence` を検証します。
    ///
    /// 責務: 時系列整列（`observedAt` / `sequence`）・ロバスト統計・適応ギャップ・PID 参照・根拠構造が仕様通り算出されることを確認します。
    func testComputesFourScalarMetricsStatisticsAndEvidence() {
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            currentPID: makeDefinition(
                request: currentPID, nameKey: "obd.pid.battery.current", unit: "A",
                masterSource: .cloudkitPublic, revision: 4
            ),
            batteryTempPID: makeDefinition(request: batteryTempPID, nameKey: "obd.pid.battery.temp", unit: "°C", revision: 2),
            socPID: makeDefinition(request: socPID, nameKey: "obd.pid.battery.soc", unit: "%", revision: 3),
            dutyPID: makeDefinition(request: dutyPID, nameKey: "obd.pid.alternator.duty", unit: "%", revision: 5)
        ]
        // 意図的に逆順・同一時刻複数 sequence を混ぜてソート順と latestValue を検証
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(20, offset: 20, request: currentPID, value: 22.0, unit: "A", canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(10, offset: 0, request: currentPID, value: -12.0, unit: "A", canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(15, offset: 20, request: currentPID, value: 18.0, unit: "A", canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(12, offset: 10, request: currentPID, value: 10.0, unit: "A", canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(1, offset: 0, request: batteryTempPID, value: 24.0, canonicalKey: CanonicalMetricKey.batteryTemperature.rawValue),
            makeSample(2, offset: 30, request: batteryTempPID, value: 28.0, canonicalKey: CanonicalMetricKey.batteryTemperature.rawValue),
            makeSample(3, offset: 0, request: socPID, value: 78.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(4, offset: 15, request: socPID, value: 82.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(5, offset: 0, request: dutyPID, value: 45.0, canonicalKey: CanonicalMetricKey.alternatorDuty.rawValue),
            makeSample(6, offset: 10, request: dutyPID, value: 65.0, canonicalKey: CanonicalMetricKey.alternatorDuty.rawValue)
        ]
        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)

        XCTAssertTrue(result.hasAnyObservation)
        XCTAssertEqual(result.observedMetricCount, 4)
        XCTAssertNil(result.odometer)

        let current = try! XCTUnwrap(result.batteryCurrent)
        XCTAssertEqual(current.id, CanonicalMetricKey.batteryCurrent.rawValue)
        XCTAssertEqual(current.unit, "A")
        XCTAssertEqual(current.statistics.sampleCount, 4)
        XCTAssertEqual(current.statistics.minimum, -12.0, accuracy: 1e-9)
        XCTAssertEqual(current.statistics.median, 14.0, accuracy: 1e-9)
        XCTAssertEqual(current.statistics.maximum, 22.0, accuracy: 1e-9)
        XCTAssertEqual(current.statistics.latestValue ?? -999, 22.0, accuracy: 1e-9)
        XCTAssertEqual(current.medianGapSeconds ?? -1, 10.0, accuracy: 1e-9)
        XCTAssertTrue(current.samplingNote?.contains("10.0 秒") == true)
        XCTAssertEqual(current.usedPIDs.first?.request, currentPID)
        XCTAssertEqual(current.usedPIDs.first?.label, "obd.pid.battery.current")
        XCTAssertEqual(current.usedPIDs.first?.definitionRevision, 4)
        XCTAssertEqual(current.usedPIDs.first?.masterSource, .cloudkitPublic)
        XCTAssertEqual(current.evidence.title, "analysis.electrical.extended.battery_current.title")
        XCTAssertEqual(current.evidence.sampleCount, 4)
        XCTAssertTrue(current.evidence.formulaExpression.contains("n = 4"))

        XCTAssertEqual(result.batteryTemperature?.statistics.median ?? -1, 26.0, accuracy: 1e-9)
        XCTAssertEqual(result.batteryTemperature?.unit, "°C")
        XCTAssertEqual(result.batterySOC?.statistics.median ?? -1, 80.0, accuracy: 1e-9)
        XCTAssertEqual(result.batterySOC?.unit, "%")
        XCTAssertEqual(result.alternatorDuty?.statistics.median ?? -1, 55.0, accuracy: 1e-9)
        XCTAssertEqual(result.alternatorDuty?.unit, "%")
    }

    /// 単位・PID ラベル・共通指標キーのフォールバック解決順位を検証します。
    ///
    /// 責務: 空白のみ値の無視、サンプル→定義→カタログの単位優先順位、および 2桁/4桁 PID の既定ラベル生成を確認します。
    func testResolvesUnitsAndPIDLabelsViaFallbacks() {
        let shortPID = OBDPIDRequest(service: 0x22, pid: 0x00A1)
        let longPID = OBDPIDRequest(service: 0x22, pid: 0x10B5)
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            shortPID: makeDefinition(
                request: shortPID, canonicalKey: "  \(CanonicalMetricKey.batteryCurrent.rawValue) ",
                nameKey: "   ", unit: "  ", revision: 1
            ),
            longPID: makeDefinition(
                request: longPID, canonicalKey: CanonicalMetricKey.batterySOC.rawValue,
                nameKey: "   ", unit: "pct", revision: 2
            )
        ]
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(1, offset: 0, request: shortPID, nameKey: " ", value: 5.0, unit: "  "),
            makeSample(2, offset: 10, request: longPID, nameKey: nil, value: 72.0, unit: " ")
        ]
        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)

        let current = try! XCTUnwrap(result.batteryCurrent)
        XCTAssertEqual(current.unit, "A")
        XCTAssertEqual(current.usedPIDs.first?.label, "obd.pid.22.A1.name")

        let soc = try! XCTUnwrap(result.batterySOC)
        XCTAssertEqual(soc.unit, "pct")
        XCTAssertEqual(soc.usedPIDs.first?.label, "obd.pid.22.10B5.name")
    }

    /// オドメータ（~41 秒間隔 `.slowThermalOrState`）の始終値・増分距離・同値許容・小数値ギャップ表記を検証します。
    ///
    /// 責務: 既知 PID フォールバック、41 秒周期での上限 90 秒設定、同値継続時の単調性維持を確認します。
    func testOdometerSlowThermalOrStateNormalAndDelta() {
        // 41s 間隔 x 4 点（同値を含む単調非減少）
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(1, offset: 0, request: stdOdoPID, value: 12345.0),
            makeSample(2, offset: 41, request: extOdoPID, value: 12345.0),
            makeSample(3, offset: 82, request: headerOdoPID, value: 12352.4),
            makeSample(4, offset: 123, request: extOdoPID, value: 12360.5)
        ]
        let result = policy.analyze(samples: samples)
        let odo = try! XCTUnwrap(result.odometer)

        XCTAssertEqual(result.observedMetricCount, 1)
        XCTAssertEqual(odo.unit, "km")
        XCTAssertEqual(odo.startKilometers, 12345.0, accuracy: 1e-9)
        XCTAssertEqual(odo.endKilometers, 12360.5, accuracy: 1e-9)
        XCTAssertEqual(odo.deltaKilometers ?? -1, 15.5, accuracy: 1e-9)
        XCTAssertTrue(odo.isMonotonicNonDecreasing)
        XCTAssertEqual(odo.sampleCount, 4)
        XCTAssertEqual(odo.medianGapSeconds ?? -1, 41.0, accuracy: 1e-9)
        XCTAssertEqual(odo.maxGapSeconds, 90.0, accuracy: 1e-9)
        XCTAssertEqual(odo.firstObservedAt, baseDate)
        XCTAssertEqual(odo.lastObservedAt, baseDate.addingTimeInterval(123))
        XCTAssertTrue(odo.samplingNote?.contains("41.0 秒") == true)
        XCTAssertEqual(odo.usedPIDs.map(\.request), [stdOdoPID, extOdoPID, headerOdoPID])
        XCTAssertEqual(odo.evidence.title, "analysis.electrical.extended.odometer.title")
        XCTAssertTrue(odo.evidence.extractionConditions.contains { $0.contains("slowThermalOrState（上限 90 秒）") })

        // 小数点付き適応上限（medianGap = 10.2s -> maxGap = 25.5s）の表記分岐も確認
        let fractionalResult = policy.analyze(samples: [
            makeSample(1, offset: 0.0, request: stdOdoPID, value: 100.0),
            makeSample(2, offset: 10.2, request: stdOdoPID, value: 101.0)
        ])
        let fractionalOdo = try! XCTUnwrap(fractionalResult.odometer)
        XCTAssertEqual(fractionalOdo.maxGapSeconds, 25.5, accuracy: 1e-9)
        XCTAssertTrue(fractionalOdo.evidence.extractionConditions.contains { $0.contains("上限 25.5 秒") })
    }

    /// オドメータ 0 件時 `nil` および 1 件のみ時の安全フォールバックを検証します。
    ///
    /// 責務: 2 点未満の場合に増分距離を算出せず `nil` とし、ギャップ既定値と制限注記が出力されることを確認します。
    func testOdometerSinglePointAndZeroSamples() {
        let zeroOdoResult = policy.analyze(samples: [
            makeSample(1, offset: 0, request: socPID, value: 85.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue)
        ])
        XCTAssertNil(zeroOdoResult.odometer)
        XCTAssertEqual(zeroOdoResult.observedMetricCount, 1)

        let singlePointResult = policy.analyze(samples: [
            makeSample(1, offset: 10, request: headerOdoPID, value: 54321.2)
        ])
        let odo = try! XCTUnwrap(singlePointResult.odometer)
        XCTAssertEqual(odo.startKilometers, 54321.2, accuracy: 1e-9)
        XCTAssertEqual(odo.endKilometers, 54321.2, accuracy: 1e-9)
        XCTAssertNil(odo.deltaKilometers)
        XCTAssertTrue(odo.isMonotonicNonDecreasing)
        XCTAssertEqual(odo.sampleCount, 1)
        XCTAssertNil(odo.medianGapSeconds)
        XCTAssertEqual(odo.maxGapSeconds, 5.0, accuracy: 1e-9)
        XCTAssertNil(odo.samplingNote)
        XCTAssertTrue(odo.evidence.limitations.contains { $0.contains("2 件未満") })
    }

    /// オドメータ単調減少異常時の増分距離防御（`nil`）を検証します。
    ///
    /// 責務: 時系列整列後に減少が検知された場合、`isMonotonicNonDecreasing == false` かつ `deltaKilometers == nil` となることを確認します。
    func testOdometerMonotonicDecreaseGuardsDeltaAsNil() {
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(1, offset: 80, request: extOdoPID, value: 20075.0),
            makeSample(2, offset: 0, request: extOdoPID, value: 20050.0),
            makeSample(3, offset: 40, request: extOdoPID, value: 20080.0)
        ]
        let result = policy.analyze(samples: samples)
        let odo = try! XCTUnwrap(result.odometer)

        XCTAssertFalse(odo.isMonotonicNonDecreasing)
        XCTAssertNil(odo.deltaKilometers)
        XCTAssertEqual(odo.startKilometers, 20050.0, accuracy: 1e-9)
        XCTAssertEqual(odo.endKilometers, 20075.0, accuracy: 1e-9)
        XCTAssertEqual(odo.sampleCount, 3)
        XCTAssertTrue(odo.evidence.limitations.contains { $0.contains("減少を検知") })
    }

    /// `.experimental`・`.localCustom`・`isDeprecated` 定義の除外を検証します。
    ///
    /// 責務: 未検証・独自定義・廃止定義が 1 件も採用されず、除外件数のみ正しくカウントされることを確認します。
    func testExcludesExperimentalLocalCustomAndDeprecatedDefinitions() {
        let deprecatedPID = OBDPIDRequest(service: 0x22, pid: 0x10B9)
        let experimentalDefPID = OBDPIDRequest(service: 0x22, pid: 0x10BA)
        let localCustomDefPID = OBDPIDRequest(service: 0x22, pid: 0x10BB)

        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            deprecatedPID: makeDefinition(request: deprecatedPID, isDeprecated: true),
            experimentalDefPID: makeDefinition(request: experimentalDefPID, status: .experimental),
            localCustomDefPID: makeDefinition(request: localCustomDefPID, origin: .localCustom)
        ]
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(1, offset: 0, request: currentPID, value: 999.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue, status: .experimental),
            makeSample(2, offset: 1, request: currentPID, value: 888.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue, origin: .localCustom),
            makeSample(3, offset: 2, request: deprecatedPID, value: 50.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(4, offset: 3, request: experimentalDefPID, value: 50.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(5, offset: 4, request: localCustomDefPID, value: 50.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(6, offset: 5, request: stdOdoPID, value: 99999.0, status: .experimental),
            makeSample(
                7, offset: 6, request: currentPID, value: 12.5,
                canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue, origin: .communityApproved
            )
        ]
        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)

        XCTAssertEqual(result.excludedUnverifiedOrLocalCustomCount, 6)
        XCTAssertEqual(result.excludedOutOfRangeOrNonFiniteCount, 0)
        XCTAssertNil(result.batterySOC)
        XCTAssertNil(result.odometer)
        XCTAssertEqual(result.batteryCurrent?.statistics.sampleCount, 1)
        XCTAssertEqual(result.batteryCurrent?.statistics.median ?? -1, 12.5, accuracy: 1e-9)
    }

    /// 非有限値・未デコード・異常時刻・定義値域外データの除外を検証します。
    ///
    /// 責務: NaN/Inf・値域超過・無効時刻が除外され、境界上の有効値のみが統計へ採用されることを確認します。
    func testExcludesNonFiniteNonDecodableAndOutOfRangeValues() {
        let definitions: [OBDPIDRequest: OBDPIDDefinition] = [
            socPID: makeDefinition(request: socPID, minVal: 0.0, maxVal: 100.0)
        ]
        let invalidDateSample = SessionTelemetrySampleInput(
            sequence: 6,
            observedAt: Date(timeIntervalSinceReferenceDate: .nan),
            request: socPID,
            value: 50.0,
            canonicalMetricKey: CanonicalMetricKey.batterySOC.rawValue
        )
        let samples: [SessionTelemetrySampleInput] = [
            makeSample(1, offset: 0, request: socPID, value: .nan, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(2, offset: 5, request: socPID, value: .infinity, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(3, offset: 10, request: socPID, value: -.infinity, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(4, offset: 15, request: socPID, value: nil, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(5, offset: 20, request: socPID, value: 50.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue, isDecodable: false),
            invalidDateSample,
            makeSample(7, offset: 25, request: socPID, value: -0.1, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(8, offset: 30, request: socPID, value: 100.1, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(9, offset: 35, request: socPID, value: 9.9, minVal: 10.0, maxVal: 90.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(10, offset: 40, request: socPID, value: 90.1, minVal: 10.0, maxVal: 90.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(11, offset: 45, request: socPID, value: 0.0, minVal: .nan, maxVal: .nan, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(12, offset: 50, request: socPID, value: 100.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue)
        ]
        let result = policy.analyze(samples: samples, resolvedDefinitions: definitions)

        XCTAssertEqual(result.excludedUnverifiedOrLocalCustomCount, 0)
        XCTAssertEqual(result.excludedOutOfRangeOrNonFiniteCount, 10)
        let soc = try! XCTUnwrap(result.batterySOC)
        XCTAssertEqual(soc.statistics.sampleCount, 2)
        XCTAssertEqual(soc.statistics.excludedOutOfRangeCount, 10)
        XCTAssertEqual(soc.statistics.minimum, 0.0, accuracy: 1e-9)
        XCTAssertEqual(soc.statistics.maximum, 100.0, accuracy: 1e-9)
    }

    /// 生成されたすべての根拠・注記テキストに安全表現違反（禁止語）が混入しないことを検証します。
    ///
    /// 責務: 正常・1 点・単調減少の全パターン出力と結果モデルの不変条件を `SessionAnalysisSafetyValidator` で保証します。
    func testOutputsPassSessionAnalysisSafetyValidator() {
        let fullResult = policy.analyze(samples: [
            makeSample(1, offset: 0, request: currentPID, value: 10.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(2, offset: 15, request: currentPID, value: 12.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(3, offset: 0, request: batteryTempPID, value: 25.0, canonicalKey: CanonicalMetricKey.batteryTemperature.rawValue),
            makeSample(4, offset: 0, request: socPID, value: 80.0, canonicalKey: CanonicalMetricKey.batterySOC.rawValue),
            makeSample(5, offset: 0, request: dutyPID, value: 50.0, canonicalKey: CanonicalMetricKey.alternatorDuty.rawValue),
            makeSample(6, offset: 0, request: stdOdoPID, value: 1000.0),
            makeSample(7, offset: 41, request: stdOdoPID, value: 1002.0)
        ])
        XCTAssertEqual(fullResult.observedMetricCount, 5)
        XCTAssertEqual(validator.validateAll(collectTexts(from: fullResult)), .valid)

        let singleOdoResult = policy.analyze(samples: [makeSample(1, offset: 0, request: stdOdoPID, value: 1000.0)])
        XCTAssertEqual(validator.validateAll(collectTexts(from: singleOdoResult)), .valid)

        let decreaseOdoResult = policy.analyze(samples: [
            makeSample(1, offset: 0, request: stdOdoPID, value: 1005.0),
            makeSample(2, offset: 41, request: stdOdoPID, value: 1001.0)
        ])
        XCTAssertEqual(validator.validateAll(collectTexts(from: decreaseOdoResult)), .valid)

        let clampedResult = ElectricalExtendedDiagnosticsResult(
            batteryCurrent: nil, batteryTemperature: nil, batterySOC: nil, alternatorDuty: nil, odometer: nil,
            excludedUnverifiedOrLocalCustomCount: -3, excludedOutOfRangeOrNonFiniteCount: -2
        )
        XCTAssertEqual(clampedResult.excludedUnverifiedOrLocalCustomCount, 0)
        XCTAssertEqual(clampedResult.excludedOutOfRangeOrNonFiniteCount, 0)
    }

    /// インスタンス/静的 `analyze(sessions:)` のセッション間ギャップ非汚染と後方互換を検証します。
    ///
    /// 責務: セッション間大空白があってもスカラー指標・オドメータの `medianGapSeconds` と `samplingNote` が汚染されないことを確認します。
    func testAnalyzeSessionsIgnoresInterSessionGapsForScalarsAndOdometer() throws {
        let session1 = [
            makeSample(1, offset: 0.0, request: currentPID, value: 8.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(2, offset: 10.0, request: currentPID, value: 12.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(3, offset: 0.0, request: stdOdoPID, value: 1_000.0),
            makeSample(4, offset: 10.0, request: stdOdoPID, value: 1_002.0)
        ]
        let session2 = [
            makeSample(5, offset: 7_200.0, request: currentPID, value: 14.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(6, offset: 7_210.0, request: currentPID, value: 16.0, canonicalKey: CanonicalMetricKey.batteryCurrent.rawValue),
            makeSample(7, offset: 7_200.0, request: stdOdoPID, value: 1_005.0),
            makeSample(8, offset: 7_210.0, request: stdOdoPID, value: 1_008.0)
        ]

        XCTAssertEqual(ElectricalExtendedDiagnosticsPolicy.analyze(sessions: []).observedMetricCount, 0)

        let instanceMulti = policy.analyze(sessions: [session1, session2])
        let staticMulti = ElectricalExtendedDiagnosticsPolicy.analyze(sessions: [session1, session2])
        XCTAssertEqual(instanceMulti, staticMulti)

        let current = try XCTUnwrap(instanceMulti.batteryCurrent)
        XCTAssertEqual(current.statistics.sampleCount, 4)
        XCTAssertEqual(current.medianGapSeconds ?? -1, 10.0, accuracy: 1e-9)
        XCTAssertEqual(current.samplingNote, "実測中央サンプリング間隔 約 10.0 秒に基づく補間限界あり")

        let odometer = try XCTUnwrap(instanceMulti.odometer)
        XCTAssertEqual(odometer.sampleCount, 4)
        XCTAssertEqual(odometer.deltaKilometers ?? -1, 8.0, accuracy: 1e-9)
        XCTAssertEqual(odometer.medianGapSeconds ?? -1, 10.0, accuracy: 1e-9)
        XCTAssertEqual(odometer.samplingNote, "実測中央サンプリング間隔 約 10.0 秒に基づく補間限界あり")

        XCTAssertEqual(policy.analyze(samples: session1), policy.analyze(sessions: [session1]))
        XCTAssertEqual(
            ElectricalExtendedDiagnosticsPolicy.analyze(samples: session1),
            ElectricalExtendedDiagnosticsPolicy.analyze(sessions: [session1])
        )
    }
}
