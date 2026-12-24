import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AnalysisSessionCacheBuilder` の `.experimental` 除外・同義指標重複排除・電装/距離抽出・指紋計算を検証します。
final class AnalysisSessionCacheBuilderTests: XCTestCase {
    private let baseDate = Date(timeIntervalSince1970: 1_760_000_000)

    /// `.experimental` 除外・重複排除（`0x22 0x10D2` vs `0x21 0x17`）・電装/MIL/消去距離/外気温抽出を検証します。
    ///
    /// 責務: `makeCachedSession` が検証済み採用サンプルのみを集計対象とし、観測 PID 集合は保持することを確認します。
    func testMakeCachedSessionExcludesExperimentalDeduplicatesSynonymsAndBuildsAuxiliarySeries() {
        let session = makeSession(offset: 0)
        let extendedATF = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)
        let legacyATF = OBDPIDRequest(service: 0x21, pid: 0x17)
        let expPID = OBDPIDRequest(service: 0x22, pid: 0x1099, header: 0x7B0)
        let unknownPID = OBDPIDRequest(service: 0x01, pid: 0xFF)
        let definitions = makeDefinitions(extendedATF: extendedATF, legacyATF: legacyATF, expPID: expPID)

        let entries = [
            makeEntry(seq: 1, offset: 0, service: 0x01, pid: 0x42, payload: [0x36, 0xB0]),
            makeEntry(seq: 2, offset: 0.1, service: 0x01, pid: 0x0C, payload: [0x17, 0x70]),
            makeEntry(seq: 3, offset: 0.2, service: 0x01, pid: 0x0D, payload: [0x3C]),
            makeEntry(seq: 4, offset: 0.3, service: 0x01, pid: 0x05, payload: [0x82]),
            makeEntry(seq: 5, offset: 0.4, service: 0x01, pid: 0x46, payload: [0x37]),
            makeEntry(seq: 6, offset: 0.5, service: 0x01, pid: 0x21, payload: [0x00, 0x10]),
            makeEntry(seq: 7, offset: 0.6, service: 0x01, pid: 0x31, payload: [0x00, 0x20]),
            makeEntry(seq: 8, offset: 0.7, service: 0x21, pid: 0x17, payload: [0x78]),
            makeEntry(seq: 9, offset: 0.8, service: 0x22, pid: 0x10D2, header: 0x7A3, payload: [0x82]),
            makeEntry(seq: 10, offset: 0.9, service: 0x22, pid: 0x1099, header: 0x7B0, payload: [0x11]),
            makeEntry(seq: 11, offset: 1.0, service: 0x01, pid: 0xFF, payload: [0x01])
        ]

        let cached = AnalysisSessionCacheBuilder.makeCachedSession(
            session: session,
            rawEntries: entries,
            snapshot: nil,
            elevations: [],
            definitions: definitions,
            evaluator: OBDPIDFormulaEvaluator(),
            metricPreferences: [:],
            requiredRequests: [extendedATF, legacyATF]
        )

        XCTAssertEqual(cached.observedPIDRequests, Set(entries.map(\.request)))
        XCTAssertTrue(cached.telemetrySamples.contains { $0.request == extendedATF })
        XCTAssertFalse(cached.telemetrySamples.contains { $0.request == legacyATF })
        XCTAssertFalse(cached.telemetrySamples.contains { $0.request == expPID })
        let unknownSample = cached.telemetrySamples.first { $0.request == unknownPID }
        XCTAssertEqual(unknownSample?.isDecodable, false)
        XCTAssertNil(unknownSample?.value)
        XCTAssertEqual(cached.electricalSamples.count, 1)
        XCTAssertEqual(cached.electricalSamples.first?.controlModuleVoltageVolts ?? -1, 14.0, accuracy: 0.01)
        XCTAssertEqual(cached.milOnDistanceKilometers ?? -1, 16.0, accuracy: 0.01)
        XCTAssertEqual(cached.distanceSinceCodesClearedKilometers ?? -1, 32.0, accuracy: 0.01)
        XCTAssertEqual(cached.obdAmbientCelsius ?? -1, 15.0, accuracy: 0.01)
    }

    private func makeDefinitions(
        extendedATF: OBDPIDRequest,
        legacyATF: OBDPIDRequest,
        expPID: OBDPIDRequest
    ) -> [OBDPIDRequest: OBDPIDDefinition] {
        let defs = [
            makeDef(service: 0x01, pid: 0x42, bytes: 2, formula: "((A*256)+B)/1000", unit: "V"),
            makeDef(service: 0x01, pid: 0x0C, bytes: 2, formula: "((A*256)+B)/4", unit: "rpm"),
            makeDef(service: 0x01, pid: 0x0D, bytes: 1, formula: "A", unit: "km/h"),
            makeDef(service: 0x01, pid: 0x05, bytes: 1, formula: "A-40", unit: "°C"),
            makeDef(service: 0x01, pid: 0x46, bytes: 1, formula: "A-40", unit: "°C"),
            makeDef(service: 0x01, pid: 0x21, bytes: 2, formula: "(A*256)+B", unit: "km"),
            makeDef(service: 0x01, pid: 0x31, bytes: 2, formula: "(A*256)+B", unit: "km"),
            OBDPIDDefinition(
                service: legacyATF.service, pid: legacyATF.pid, canonicalMetricKey: "at_fluid_temperature",
                nameKey: "legacy", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, sourceURI: "t://l", revision: 1
            ),
            OBDPIDDefinition(
                service: extendedATF.service, pid: extendedATF.pid, header: extendedATF.header,
                vehicleModelCode: "ZD8", canonicalMetricKey: "at_fluid_temperature",
                nameKey: "ext", requiredByteCount: 1, formula: "A-40", unit: "°C",
                minimumValue: -40, maximumValue: 215, sourceURI: "t://e", revision: 1
            ),
            OBDPIDDefinition(
                service: expPID.service, pid: expPID.pid, header: expPID.header,
                vehicleModelCode: "ZD8", nameKey: "exp", requiredByteCount: 1, formula: "A", unit: "raw",
                minimumValue: nil, maximumValue: nil, verificationStatus: .experimental,
                sourceURI: "t://x", revision: 1
            )
        ]
        return Dictionary(uniqueKeysWithValues: defs.map { ($0.request, $0) })
    }

    private func makeDef(service: UInt8, pid: UInt16, bytes: Int, formula: String, unit: String) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service, pid: pid, nameKey: "pid.\(service).\(pid)",
            requiredByteCount: bytes, formula: formula, unit: unit,
            minimumValue: nil, maximumValue: nil, sourceURI: "t://\(pid)", revision: 1
        )
    }

    private func makeSession(offset: TimeInterval) -> ConnectionSession {
        var session = ConnectionSession(
            accountIdentifier: "cache-builder-acc",
            startedAt: baseDate.addingTimeInterval(offset)
        )
        session.endedAt = baseDate.addingTimeInterval(offset + 10)
        session.endReason = .userDisconnected
        return session
    }

    private func makeEntry(
        seq: Int64,
        offset: TimeInterval,
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        payload: [UInt8]
    ) -> ConnectionSessionRawLogEntry {
        ConnectionSessionRawLogEntry(
            sequence: seq,
            observedAt: baseDate.addingTimeInterval(offset),
            batchElapsedNanoseconds: UInt64(seq * 100),
            service: service,
            pid: pid,
            header: header,
            payload: payload
        )
    }
}
