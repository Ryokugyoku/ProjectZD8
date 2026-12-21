import Foundation
import XCTest
@testable import ProjectZD8

/// `ConnectionSessionDrivingKPIExtractor` の4 PID最大値抽出・氷点下温度・異常値スキップ・ピーク境界・回帰一致を検証します。
final class ConnectionSessionDrivingKPIExtractorTests: XCTestCase {
    /// 標準4 PIDの定義辞書です。
    private let definitions = ConnectionSessionDrivingKPIExtractor.definitionLookup(from: StandardOBDPIDSeed.definitions)
    /// 抽出器本体です。
    private let extractor = ConnectionSessionDrivingKPIExtractor()

    /// 対象4 PIDが仕様通り（`0x01/0x0C, 0x0D, 0x5C, 0x05`）であり、`definitionLookup` が対象外を除外・先頭優先することを検証します。
    ///
    /// 責務: KPI対象のPID集合と定義辞書の構築規則を確認します。
    func testTargetRequestsAndDefinitionLookupFilterAndPreferFirst() {
        let expected: Set<OBDPIDRequest> = [
            OBDPIDRequest(service: 0x01, pid: 0x0C),
            OBDPIDRequest(service: 0x01, pid: 0x0D),
            OBDPIDRequest(service: 0x01, pid: 0x5C),
            OBDPIDRequest(service: 0x01, pid: 0x05)
        ]
        XCTAssertEqual(ConnectionSessionDrivingKPIExtractor.targetRequests, expected)
        XCTAssertEqual(Set(definitions.keys), expected)

        let customFirst = makeDefinition(pid: 0x0C, requiredByteCount: 2, formula: "A * 256 + B", unit: "rpm")
        let customDuplicate = makeDefinition(pid: 0x0C, requiredByteCount: 2, formula: "A", unit: "rpm")
        let unrelated = makeDefinition(pid: 0x04, requiredByteCount: 1, formula: "A", unit: "%")
        let lookup = ConnectionSessionDrivingKPIExtractor.definitionLookup(from: [customFirst, customDuplicate, unrelated])

        XCTAssertEqual(lookup.count, 1)
        XCTAssertEqual(lookup[ConnectionSessionDrivingKPIExtractor.rpmRequest]?.formula, "A * 256 + B")
    }

    /// 4 PIDすべての最大値を順序に依存せず正しく抽出し、一部PIDのみ取得時は未取得指標を `nil`（0埋め禁止）にすることを検証します。
    ///
    /// 責務: 全4指標抽出および部分取得時の `nil` 維持を確認します。
    func testExtractMaximumsAcrossAllFourPIDsAndPreservesNilForMissingPIDs() {
        let computedAt = Date(timeIntervalSince1970: 5_000)
        let entries = [
            rawEntry(sequence: 1, pid: 0x0C, payload: [0x1B, 0x58]), // (27*256+88)/4 = 1750 rpm
            rawEntry(sequence: 2, pid: 0x0C, payload: [0x6D, 0x60]), // (109*256+96)/4 = 7000 rpm
            rawEntry(sequence: 3, pid: 0x0C, payload: [0x3E, 0x80]), // 4000 rpm
            rawEntry(sequence: 4, pid: 0x0D, payload: [85]),          // 85 km/h
            rawEntry(sequence: 5, pid: 0x0D, payload: [132]),         // 132 km/h
            rawEntry(sequence: 6, pid: 0x5C, payload: [145]),         // 105 °C
            rawEntry(sequence: 7, pid: 0x5C, payload: [162]),         // 122 °C
            rawEntry(sequence: 8, pid: 0x05, payload: [128]),         // 88 °C
            rawEntry(sequence: 9, pid: 0x05, payload: [141])          // 101 °C
        ]

        let full = extractor.extract(from: entries, definitions: definitions, computedAt: computedAt)
        XCTAssertEqual(full.maxRPM, 7_000)
        XCTAssertEqual(full.maxSpeedKilometersPerHour, 132)
        XCTAssertEqual(full.maxOilTemperatureCelsius, 122)
        XCTAssertEqual(full.maxCoolantTemperatureCelsius, 101)
        XCTAssertEqual(full.computedAt, computedAt)
        XCTAssertTrue(full.hasAnyMetric)

        let partial = extractor.extract(
            from: [rawEntry(sequence: 1, pid: 0x0C, payload: [0x0F, 0xA0])], // 1000 rpm
            definitions: definitions,
            computedAt: computedAt
        )
        XCTAssertEqual(partial.maxRPM, 1_000)
        XCTAssertNil(partial.maxSpeedKilometersPerHour)
        XCTAssertNil(partial.maxOilTemperatureCelsius)
        XCTAssertNil(partial.maxCoolantTemperatureCelsius)
        XCTAssertTrue(partial.hasAnyMetric)
    }

    /// 氷点下の油温・水温が `0` に化けず負の最大値として正しく比較・保持されることを検証します。
    ///
    /// 責務: `0` 初期値比較バグの回帰防止として `-40°C` や `-15°C` の最大値抽出を確認します。
    func testExtractSubZeroTemperaturesDoesNotClampToZero() {
        let computedAt = Date(timeIntervalSince1970: 6_000)
        let entries = [
            rawEntry(sequence: 1, pid: 0x05, payload: [0]),  // -40 °C
            rawEntry(sequence: 2, pid: 0x05, payload: [25]), // -15 °C
            rawEntry(sequence: 3, pid: 0x05, payload: [10]), // -30 °C
            rawEntry(sequence: 4, pid: 0x5C, payload: [0])   // -40 °C
        ]

        let kpi = extractor.extract(from: entries, definitions: definitions, computedAt: computedAt)

        XCTAssertEqual(kpi.maxCoolantTemperatureCelsius, -15)
        XCTAssertEqual(kpi.maxOilTemperatureCelsius, -40)
        XCTAssertNil(kpi.maxRPM)
        XCTAssertNil(kpi.maxSpeedKilometersPerHour)
        XCTAssertTrue(kpi.hasAnyMetric)
    }

    /// 0件時・非有限値・不正バイト長・数式評価不能・対象外PIDが安全にスキップされることを検証します。
    ///
    /// 責務: 破損バイト列や対象外PIDでも例外で落ちず、有効値のみを集計または全 `nil` として確定することを確認します。
    func testSkipsInvalidBytesNonDecodableDefinitionsNonFiniteValuesAndEmptyInput() {
        let computedAt = Date(timeIntervalSince1970: 7_000)

        let empty = extractor.extract(from: [], definitions: definitions, computedAt: computedAt)
        XCTAssertEqual(empty, ConnectionSessionDrivingKPI(computedAt: computedAt))
        XCTAssertFalse(empty.hasAnyMetric)

        let faultyDefinitions: [OBDPIDRequest: OBDPIDDefinition] = [
            ConnectionSessionDrivingKPIExtractor.rpmRequest: makeDefinition(
                pid: 0x0C, requiredByteCount: 2, formula: "(A * 256 + B) / 4", unit: "rpm"
            ),
            ConnectionSessionDrivingKPIExtractor.speedRequest: makeDefinition(
                pid: 0x0D, requiredByteCount: nil, formula: nil, unit: "km/h"
            ),
            ConnectionSessionDrivingKPIExtractor.oilTemperatureRequest: makeDefinition(
                pid: 0x5C, requiredByteCount: 1, formula: "A / 0", unit: "°C"
            )
        ]
        let entries = [
            rawEntry(sequence: 1, pid: 0x0C, payload: [0x10]),             // バイト不足
            rawEntry(sequence: 2, pid: 0x0D, payload: [80]),               // isDecodable == false
            rawEntry(sequence: 3, pid: 0x5C, payload: [50]),               // ゼロ除算
            rawEntry(sequence: 4, pid: 0x04, payload: [50]),               // 対象外 PID
            rawEntry(sequence: 5, pid: 0x05, payload: [100]),              // 定義不在
            rawEntry(sequence: 6, pid: 0x0C, payload: [0x1F, 0x40])        // 有効: 2000 rpm
        ]

        var accumulator = extractor.makeAccumulator()
        accumulator.record(request: ConnectionSessionDrivingKPIExtractor.rpmRequest, value: .nan)
        accumulator.record(request: ConnectionSessionDrivingKPIExtractor.speedRequest, value: .infinity)
        accumulator.record(request: OBDPIDRequest(service: 0x01, pid: 0x04), value: 99)
        extractor.ingest(entries, definitions: faultyDefinitions, into: &accumulator)
        let kpi = accumulator.finalize(computedAt: computedAt)

        XCTAssertEqual(kpi.maxRPM, 2_000)
        XCTAssertNil(kpi.maxSpeedKilometersPerHour)
        XCTAssertNil(kpi.maxOilTemperatureCelsius)
        XCTAssertNil(kpi.maxCoolantTemperatureCelsius)
    }

    /// 高温ピーク強調閾値の境界値（水温 `99.9` vs `100.0`、油温 `119.9` vs `120.0`）と単位・有限値ガードを検証します。
    ///
    /// 責務: `peakThresholdCelsius` と `isPeakExceeded` 系メソッドが仕様通りの境界・摂氏判定を行うことを確認します。
    func testPeakThresholdsAndCelsiusGuards() {
        XCTAssertNil(ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(for: ConnectionSessionDrivingKPIExtractor.rpmRequest))
        XCTAssertNil(ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(for: ConnectionSessionDrivingKPIExtractor.speedRequest))
        XCTAssertEqual(
            ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(for: ConnectionSessionDrivingKPIExtractor.coolantTemperatureRequest),
            100
        )
        XCTAssertEqual(
            ConnectionSessionDrivingKPIExtractor.peakThresholdCelsius(for: ConnectionSessionDrivingKPIExtractor.oilTemperatureRequest),
            120
        )

        XCTAssertFalse(ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(99.9))
        XCTAssertTrue(ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(100.0))
        XCTAssertTrue(ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(100.0, unit: "℃"))
        XCTAssertFalse(ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(100.0, unit: "°F"))
        XCTAssertFalse(ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(.nan))

        XCTAssertFalse(ConnectionSessionDrivingKPIExtractor.isOilPeakExceeded(119.9))
        XCTAssertTrue(ConnectionSessionDrivingKPIExtractor.isOilPeakExceeded(120.0))
        XCTAssertTrue(ConnectionSessionDrivingKPIExtractor.isOilPeakExceeded(120.0, unit: "℃"))
        XCTAssertFalse(ConnectionSessionDrivingKPIExtractor.isOilPeakExceeded(.infinity))
        XCTAssertFalse(ConnectionSessionDrivingKPIExtractor.isPeakExceeded(value: 200, unit: "°C", threshold: nil))
    }

    /// 同一Rawログから算出した結果が `SessionAnalysisSummaryStats` の該当4指標・高温ピーク判定と一致することを検証します。
    ///
    /// 責務: Domain共通定義とAnalysis代表統計の計算・閾値ロジック間の回帰一致を確認します。
    func testMatchesSessionAnalysisSummaryStatsForSharedFourPIDs() throws {
        let entries = [
            rawEntry(sequence: 1, pid: 0x0C, payload: [0x50, 0x00]), // 5120 rpm
            rawEntry(sequence: 2, pid: 0x0D, payload: [108]),         // 108 km/h
            rawEntry(sequence: 3, pid: 0x05, payload: [140]),         // 100 °C (peak)
            rawEntry(sequence: 4, pid: 0x5C, payload: [159])          // 119 °C (not peak)
        ]
        let kpi = extractor.extract(from: entries, definitions: definitions, computedAt: Date(timeIntervalSince1970: 1))
        let evaluator = OBDPIDFormulaEvaluator()

        let pidSeries: [SessionPIDSeries] = try [
            ConnectionSessionDrivingKPIExtractor.rpmRequest,
            ConnectionSessionDrivingKPIExtractor.speedRequest,
            ConnectionSessionDrivingKPIExtractor.coolantTemperatureRequest,
            ConnectionSessionDrivingKPIExtractor.oilTemperatureRequest
        ].map { request in
            let def = try XCTUnwrap(definitions[request])
            let matching = entries.filter { OBDPIDRequest(service: $0.service, pid: $0.pid) == request }
            let values = try matching.map { try evaluator.evaluate(def, bytes: $0.payload) }
            let maxVal = try XCTUnwrap(values.max())
            return SessionPIDSeries(
                id: request,
                nameKey: def.nameKey,
                unit: def.unit,
                vehicleModelCode: nil,
                totalPointCount: values.count,
                minimumValue: values.min() ?? maxVal,
                averageValue: values.reduce(0, +) / Double(values.count),
                maximumValue: maxVal,
                latestValue: values.last ?? maxVal,
                interpretationKey: "analysis.trend.guide.generic",
                points: []
            )
        }

        let summaryStats = SessionAnalysisSummaryStats(pidSeries: pidSeries)
        let byID = Dictionary(uniqueKeysWithValues: summaryStats.items.map { ($0.id, $0) })

        XCTAssertEqual(kpi.maxRPM, byID["max-rpm"]?.value)
        XCTAssertEqual(kpi.maxSpeedKilometersPerHour, byID["max-speed"]?.value)
        XCTAssertEqual(kpi.maxCoolantTemperatureCelsius, byID["max-coolant"]?.value)
        XCTAssertEqual(kpi.maxOilTemperatureCelsius, byID["max-oil"]?.value)
        XCTAssertEqual(
            ConnectionSessionDrivingKPIExtractor.isCoolantPeakExceeded(try XCTUnwrap(kpi.maxCoolantTemperatureCelsius)),
            byID["max-coolant"]?.isHighlightedPeak
        )
        XCTAssertEqual(
            ConnectionSessionDrivingKPIExtractor.isOilPeakExceeded(try XCTUnwrap(kpi.maxOilTemperatureCelsius)),
            byID["max-oil"]?.isHighlightedPeak
        )
    }

    private func rawEntry(sequence: Int64, pid: UInt8, payload: [UInt8]) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: sequence,
            observedAt: Date(timeIntervalSince1970: TimeInterval(sequence)),
            batchElapsedNanoseconds: UInt64(sequence) * 1_000,
            service: 0x01,
            pid: pid,
            payload: payload
        )
    }

    private func makeDefinition(pid: UInt8, requiredByteCount: Int?, formula: String?, unit: String) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x01,
            pid: pid,
            nameKey: "test.pid.\(pid)",
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: unit,
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "https://example.com",
            revision: 1
        )
    }
}
