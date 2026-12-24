import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ELM327NegativeResponseParser`・`ELM327PIDResponseParser` 拡張および `ELM327Command` 拡張を検証します。
final class ELM327NegativeResponseAndParserTests: XCTestCase {
    private let nrcParser = ELM327NegativeResponseParser()
    private let responseParser = ELM327PIDResponseParser()

    /// 先頭バイト厳密一致により正応答データ内の `0x7F` をNRC誤検出しないことを検証します。
    ///
    /// 責務: `[0x7F, service, nrc]` の先頭位置のみ抽出し、ペイロード中の `0x7F` バイト列を無視することを確認します。
    func testNegativeResponseIgnores7FInsidePositivePayloadAndResolvesPending() {
        let falsePositivePayload: [UInt8] = [0x62, 0x10, 0x29, 0x7F, 0x22, 0x31]
        XCTAssertNil(nrcParser.parse(falsePositivePayload, requestedService: 0x22))
        XCTAssertNil(nrcParser.parse([0x7F, 0x21, 0x31], requestedService: 0x22))
        XCTAssertNil(nrcParser.parse([0x7F, 0x22], requestedService: 0x22))

        XCTAssertEqual(nrcParser.parse([0x7F, 0x22, 0x11], requestedService: 0x22), .serviceNotSupported)
        XCTAssertEqual(nrcParser.parse([0x7F, 0x22, 0x31], requestedService: 0x22), .requestOutOfRange)

        let pendingThenOutOfRange = nrcParser.resolve(
            from: [[0x7F, 0x22, 0x78], [0x7F, 0x22, 0x31]],
            requestedService: 0x22
        )
        XCTAssertEqual(pendingThenOutOfRange, .requestOutOfRange)

        let pendingOnly = nrcParser.resolve(from: [[0x7F, 0x22, 0x78]], requestedService: 0x22)
        XCTAssertEqual(pendingOnly, .responsePending)
    }

    /// `parseDetailed` が Service `0x22`（2バイトDID）正応答、`0x78` 後続正応答、他ECU除外を正しく判定することを検証します。
    ///
    /// 責務: `expectedResponseHeader` による `ATH1` ECU 分離および2バイトDIDヘッダー厳密照合を確認します。
    func testParseDetailedService22PositiveAndFilteredATH1Responses() throws {
        let steeringRequest = OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0)

        let ath0WithPending = "7F 22 78\r62 10 29 7F 22 31\r"
        let outcome = responseParser.parseDetailed(ath0WithPending, request: steeringRequest)
        XCTAssertEqual(outcome, .responded([0x7F, 0x22, 0x31]))
        XCTAssertEqual(outcome.specificTransportOutcome, .responded([0x7F, 0x22, 0x31]))
        XCTAssertEqual(try responseParser.parse(ath0WithPending, request: steeringRequest), [0x7F, 0x22, 0x31])

        let wrongDID = responseParser.parseDetailed("62 10 2A 00 10\r", request: steeringRequest)
        XCTAssertEqual(wrongDID, .malformed)

        let multiECUATH1 = "7AA 05 62 10 29 AA BB 00 00\r7B8 05 62 10 29 01 02 00 00\r"
        let filtered = responseParser.parseDetailed(
            multiECUATH1,
            request: steeringRequest,
            expectedResponseHeader: 0x7B8
        )
        XCTAssertEqual(filtered, .responded([0x01, 0x02]))

        let otherECUOnly = responseParser.parseDetailed(
            "7AA 03 7F 22 11 00 00 00 00\r",
            request: steeringRequest,
            expectedResponseHeader: 0x7B8
        )
        XCTAssertEqual(otherECUOnly, .malformed)
    }

    /// `parseDetailed` の各異常分類（`.negativeResponse`, `.noData`, `.rejected`, `.malformed`）と `parse` のエラー変換を検証します。
    ///
    /// 責務: 否定応答・無応答・拒否・形式不正が意図した `ELM327PIDParseOutcome` と `OBDPIDTelemetryError` へ変換されることを確認します。
    func testParseDetailedErrorOutcomesAndLegacyParseThrows() {
        let request = OBDPIDRequest(service: 0x22, pid: 0x10D2, header: 0x7A3)

        let nrc11 = responseParser.parseDetailed("7F 22 11\r", request: request)
        XCTAssertEqual(nrc11, .negativeResponse(.serviceNotSupported))
        XCTAssertEqual(nrc11.specificTransportOutcome, .negativeResponse(.serviceNotSupported))

        let noData = responseParser.parseDetailed("NO DATA\r", request: request)
        XCTAssertEqual(noData, .noData)
        XCTAssertEqual(noData.specificTransportOutcome, .noData)

        let rejected = responseParser.parseDetailed("CAN ERROR\r", request: request)
        XCTAssertEqual(rejected, .rejected)
        XCTAssertEqual(rejected.specificTransportOutcome, .rejected)

        let malformed = responseParser.parseDetailed("INVALID HEX\r", request: request)
        XCTAssertEqual(malformed, .malformed)
        XCTAssertEqual(malformed.specificTransportOutcome, .malformed)

        XCTAssertThrowsError(try responseParser.parse("7F 22 31\r", request: request)) {
            XCTAssertEqual($0 as? OBDPIDTelemetryError, .commandRejected)
        }
        XCTAssertThrowsError(try responseParser.parse("INVALID HEX\r", request: request)) {
            XCTAssertEqual($0 as? OBDPIDTelemetryError, .malformedResponse)
        }
    }

    /// `ELM327Command` の `ATCRA`・`0x22`（`%02X%04X`）・範囲外PID/ヘッダー/書込サービスの拒否を検証します。
    ///
    /// 責務: 読取専用コマンドの符号化形式と11bit/8bit範囲・書込系サービス遮断を確認します。
    func testELM327ExtendedCommandEncodingAndGuards() {
        XCTAssertEqual(ELM327Command.clearReceiveAddress.rawValue, "ATCRA")
        XCTAssertEqual(ELM327Command.clearReceiveAddress.encodedData, Data("ATCRA\r".utf8))

        XCTAssertNil(ELM327CurrentDataCommand(request: .init(service: 0x01, pid: 0x100)))
        XCTAssertNil(ELM327CurrentDataCommand(request: .init(service: 0x22, pid: 0x10)))
        XCTAssertNotNil(ELM327CurrentDataCommand(request: .init(service: 0x01, pid: 0xA6)))

        let udsDef = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            vehicleModelCode: "ZD8",
            nameKey: "test.steering",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            sourceURI: "projectzd8://test",
            revision: 2
        )
        let cmd = ELM327VehicleSpecificPIDCommand(definition: udsDef)
        XCTAssertEqual(cmd?.requestID, "221029")
        XCTAssertEqual(cmd?.encodedData, Data("221029\r".utf8))
        XCTAssertEqual(cmd?.request, OBDPIDRequest(service: 0x22, pid: 0x1029, header: 0x7B0))

        let legacyDef = OBDPIDDefinition(
            service: 0x21, pid: 0x02, header: 0x7E0, vehicleModelCode: "ZD8",
            nameKey: "test.legacy21", requiredByteCount: 4, formula: "A", unit: "km",
            minimumValue: nil, maximumValue: nil, sourceURI: "projectzd8://test", revision: 1
        )
        let legacyCmd = ELM327VehicleSpecificPIDCommand(definition: legacyDef)
        XCTAssertEqual(legacyCmd?.requestID, "2102")
        XCTAssertEqual(legacyCmd?.encodedData, Data("2102\r".utf8))

        let writeDef = OBDPIDDefinition(
            service: 0x2E,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: "ZD8",
            nameKey: "test.write",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "projectzd8://test",
            revision: 1
        )
        XCTAssertNil(ELM327VehicleSpecificPIDCommand(definition: writeDef))

        let outOfRangeHeaderDef = OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x800,
            vehicleModelCode: "ZD8",
            nameKey: "test.hdr",
            requiredByteCount: 1,
            formula: "A",
            unit: "u",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "projectzd8://test",
            revision: 1
        )
        XCTAssertNil(ELM327VehicleSpecificPIDCommand(definition: outOfRangeHeaderDef))
        XCTAssertNil(ELM327TransmitHeaderCommand(header: 0x800))
    }
}
