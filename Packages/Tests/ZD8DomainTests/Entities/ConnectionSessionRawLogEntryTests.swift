import Foundation
import XCTest
@testable import ZD8Domain

/// `ConnectionSessionRawLogEntry` の拡張 PID 判定境界、配列/任意列での集約、および後方互換符号化を検証します。
final class ConnectionSessionRawLogEntryTests: XCTestCase {
    /// 標準 PID（8bit 境界 `pid == 255`・`header == nil`・非 `0x22` サービス）は拡張形式不要と判定します。
    ///
    /// 責務: `pid == 255` や非 `0x22` サービスが誤って拡張形式 `v3` と判定されない境界を確認します。
    func testStandardPIDEntriesUpTo255DoNotRequireExtendedPIDFormat() {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        let pid0 = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: baseDate,
            batchElapsedNanoseconds: 100,
            service: 0x01,
            pid: 0x00,
            header: nil,
            payload: [0x01]
        )
        let pid255 = ConnectionSessionRawLogEntry(
            sequence: 1,
            observedAt: baseDate,
            batchElapsedNanoseconds: 200,
            service: 0x01,
            pid: 255,
            header: nil,
            payload: [0x02]
        )
        let service09 = ConnectionSessionRawLogEntry(
            sequence: 2,
            observedAt: baseDate,
            batchElapsedNanoseconds: 300,
            service: 0x09,
            pid: 0x02,
            header: nil,
            payload: [0x03]
        )

        XCTAssertFalse(pid0.requiresExtendedPIDFormat)
        XCTAssertFalse(pid255.requiresExtendedPIDFormat)
        XCTAssertFalse(service09.requiresExtendedPIDFormat)
        XCTAssertEqual(pid255.request, OBDPIDRequest(service: 0x01, pid: 255, header: nil))
    }

    /// `pid > 255`（境界 `256`）・`header != nil`・`service == 0x22` のいずれかを満たす場合に拡張形式必要と判定します。
    ///
    /// 責務: 3 条件それぞれの単独成立時に `requiresExtendedPIDFormat` が `true` を返す境界を確認します。
    func testExtendedPIDBoundaryConditionsRequireExtendedPIDFormat() {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        let pid256 = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: baseDate,
            batchElapsedNanoseconds: 100,
            service: 0x01,
            pid: 256,
            header: nil,
            payload: [0x01]
        )
        let withHeader = ConnectionSessionRawLogEntry(
            sequence: 1,
            observedAt: baseDate,
            batchElapsedNanoseconds: 200,
            service: 0x01,
            pid: 0x0C,
            header: 0x7E0,
            payload: [0x02]
        )
        let service22LowPID = ConnectionSessionRawLogEntry(
            sequence: 2,
            observedAt: baseDate,
            batchElapsedNanoseconds: 300,
            service: 0x22,
            pid: 0x01,
            header: nil,
            payload: [0x03]
        )

        XCTAssertTrue(pid256.requiresExtendedPIDFormat)
        XCTAssertTrue(withHeader.requiresExtendedPIDFormat)
        XCTAssertTrue(service22LowPID.requiresExtendedPIDFormat)
        XCTAssertEqual(withHeader.request, OBDPIDRequest(service: 0x01, pid: 0x0C, header: 0x7E0))
    }

    /// 空配列・標準のみ配列・混在配列および一般 `Sequence` で `requiresExtendedPIDFormat` を正しく集約します。
    ///
    /// 責務: 空および標準のみの列で `false`、1 件でも拡張条件を含む列で `true` となることを確認します。
    func testSequenceAggregationHandlesEmptyStandardAndMixedEntries() {
        let baseDate = Date(timeIntervalSince1970: 1_000)
        let std = ConnectionSessionRawLogEntry(
            sequence: 0, observedAt: baseDate, batchElapsedNanoseconds: 1,
            service: 0x01, pid: 255, payload: [0x01]
        )
        let did16 = ConnectionSessionRawLogEntry(
            sequence: 1, observedAt: baseDate, batchElapsedNanoseconds: 2,
            service: 0x01, pid: 256, payload: [0x02]
        )
        let headerOnly = ConnectionSessionRawLogEntry(
            sequence: 2, observedAt: baseDate, batchElapsedNanoseconds: 3,
            service: 0x21, pid: 0x02, header: 0x7B0, payload: [0x03]
        )
        let service22 = ConnectionSessionRawLogEntry(
            sequence: 3, observedAt: baseDate, batchElapsedNanoseconds: 4,
            service: 0x22, pid: 0x10, payload: [0x04]
        )

        XCTAssertFalse([ConnectionSessionRawLogEntry]().requiresExtendedPIDFormat)
        XCTAssertFalse([std].requiresExtendedPIDFormat)
        XCTAssertTrue([std, did16].requiresExtendedPIDFormat)
        XCTAssertTrue([std, headerOnly].requiresExtendedPIDFormat)
        XCTAssertTrue([std, service22].requiresExtendedPIDFormat)
        XCTAssertTrue(AnySequence([std, service22]).requiresExtendedPIDFormat)
        XCTAssertFalse(AnySequence([std]).requiresExtendedPIDFormat)
    }

    /// `Codable` 往復で `header == nil` 時のキー省略と拡張項目の保持を確認します。
    ///
    /// 責務: `v2` 互換の JSON 表現と `v3` 拡張項目の符号化・復号が破壊されないことを確認します。
    func testCodableRoundTripsAndOmitsNilOptionalKeys() throws {
        let baseDate = Date(timeIntervalSince1970: 2_000)
        let standard = ConnectionSessionRawLogEntry(
            sequence: 0, observedAt: baseDate, batchElapsedNanoseconds: 10,
            service: 0x01, pid: 0x0C, payload: [0x1A, 0x2B]
        )
        let extended = ConnectionSessionRawLogEntry(
            sequence: 1, observedAt: baseDate, batchElapsedNanoseconds: 20,
            service: 0x22, pid: 0x1029, header: 0x7B0, payload: [0x00, 0x10],
            monotonicNanoseconds: 9_000, segmentOrdinal: 2
        )

        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let standardData = try encoder.encode(standard)
        let standardObject = try XCTUnwrap(JSONSerialization.jsonObject(with: standardData) as? [String: Any])
        XCTAssertNil(standardObject["header"])
        XCTAssertNil(standardObject["monotonicNanoseconds"])
        XCTAssertNil(standardObject["segmentOrdinal"])
        XCTAssertEqual(try decoder.decode(ConnectionSessionRawLogEntry.self, from: standardData), standard)

        let extendedData = try encoder.encode(extended)
        XCTAssertEqual(try decoder.decode(ConnectionSessionRawLogEntry.self, from: extendedData), extended)
    }
}
