import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `ConnectionSessionDrivingKPIExtractor` と `SessionAnalysisSummaryStats` の4指標・高温ピーク判定の回帰一致を検証します。
final class ConnectionSessionDrivingKPIExtractorSummaryConsistencyTests: XCTestCase {
    /// 同一Rawログから算出した結果が `SessionAnalysisSummaryStats` の該当4指標・高温ピーク判定と一致することを検証します。
    ///
    /// 責務: Domain共通定義とAnalysis代表統計の計算・閾値ロジック間の回帰一致を確認します。
    func testMatchesSessionAnalysisSummaryStatsForSharedFourPIDs() throws {
        let definitions = ConnectionSessionDrivingKPIExtractor.definitionLookup(from: StandardOBDPIDSeed.definitions)
        let extractor = ConnectionSessionDrivingKPIExtractor()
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
            pid: UInt16(pid),
            payload: payload
        )
    }
}
