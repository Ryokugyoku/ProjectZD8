import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ELM327FreezeFrameResponseParser` の Service 02（3 バイトヘッダ生抽出・`02 02 00`・異常分類）を検証します。
final class ELM327FreezeFrameResponseParserTests: XCTestCase {
    private let parser = ELM327FreezeFrameResponseParser()

    /// CAN `ATH1` / `ATH0` の単一・マルチフレームから Service 02 の 3 バイトヘッダ後生ペイロードが抽出されることを検証します。
    ///
    /// 責務: `[42, <PID>, 00, <Data...>]` の 3 バイトヘッダ除去、1 バイト・2 バイト・マルチフレーム長抽出、および `parseReading` を確認します。
    func testExtractsRawPayloadForCANSingleAndMultiFrameResponses() {
        let single1Byte = parser.parseReading("7E8 04 42 05 00 7E AA AA AA\r", pid: 0x05)
        XCTAssertEqual(single1Byte, FreezeFrameRawReading(pid: 0x05, status: .rawPayload([0x7E])))

        let single2Bytes = parser.parseStatus("42 0C 00 1A F8\r", pid: 0x0C)
        XCTAssertEqual(single2Bytes, .rawPayload([0x1A, 0xF8]))

        let multiFrame = "7E8 10 08 42 0B 00 11 22 33\r7E8 21 44 55 AA AA AA AA AA\r"
        XCTAssertEqual(
            parser.parseStatus(multiFrame, pid: 0x0B),
            .rawPayload([0x11, 0x22, 0x33, 0x44, 0x55])
        )
    }

    /// `expectedResponseHeader` 指定時に期待 ECU の応答だけを採用し、別 ECU 応答を除外することを検証します。
    ///
    /// 責務: 複数 ECU 混在時は期待ヘッダー（`0x7E8` 等）を優先し、不一致 ECU のみなら `.malformed`、`ATH0` は通過することを確認します。
    func testFiltersMessagesByExpectedResponseHeader() {
        let multiECU = "7E9 04 42 05 00 50 AA AA AA\r7E8 04 42 05 00 7E AA AA AA\r"
        XCTAssertEqual(
            parser.parseStatus(multiECU, pid: 0x05, expectedResponseHeader: 0x7E8),
            .rawPayload([0x7E])
        )
        XCTAssertEqual(
            parser.parseStatus("7E9 04 42 05 00 50 AA AA AA\r", pid: 0x05, expectedResponseHeader: 0x7E8),
            .malformed
        )
        XCTAssertEqual(
            parser.parseStatus("42 05 00 7E\r", pid: 0x05, expectedResponseHeader: 0x7E8),
            .rawPayload([0x7E])
        )
    }

    /// `02 02 00` 応答からトリガー DTC コード文字列を抽出し、`0x0000` やバイト不足を `nil` にすることを検証します。
    ///
    /// 責務: `parseTriggerDTCCode` と `decodeTriggerDTCCode(from:)` の正常抽出・`0x0000` 除外・長不足拒否を確認します。
    func testExtractsTriggerDTCCodeAndRejectsZeroOrShortPayloads() {
        XCTAssertEqual(
            parser.parseTriggerDTCCode("7E8 05 42 02 00 03 01 AA AA\r"),
            "P0301"
        )
        XCTAssertEqual(
            parser.parseTriggerDTCCode("42 02 00 C1 00\r"),
            "U0100"
        )
        XCTAssertNil(parser.parseTriggerDTCCode("7E8 05 42 02 00 00 00 AA AA\r"))
        XCTAssertNil(parser.parseTriggerDTCCode("7E8 04 42 02 00 03 AA AA AA\r"))
        XCTAssertNil(parser.parseTriggerDTCCode("NO DATA\r"))

        XCTAssertEqual(parser.decodeTriggerDTCCode(from: [0x04, 0x20]), "P0420")
        XCTAssertNil(parser.decodeTriggerDTCCode(from: [0x00, 0x00]))
        XCTAssertNil(parser.decodeTriggerDTCCode(from: [0x03]))
        XCTAssertNil(parser.decodeTriggerDTCCode(from: []))
    }

    /// 非 CAN 応答および `BUS INIT: ... OK` 混在時でもデータ本体が正しく抽出されることを検証します。
    ///
    /// 責務: `BUS INIT: ... OK` 行が除去され、非 CAN 行の PID データおよび `02 02 00` DTC が正常解析されることを確認します。
    func testParsesNonCANResponsesWithBusInitOK() {
        let coolantResponse = "BUS INIT: ... OK\rSEARCHING...\r42 05 00 7A\r"
        XCTAssertEqual(parser.parseStatus(coolantResponse, pid: 0x05), .rawPayload([0x7A]))

        let triggerResponse = "BUS INIT: ... OK\r42 02 00 04 20\r"
        XCTAssertEqual(parser.parseTriggerDTCCode(triggerResponse), "P0420")

        let busInitError = "BUS INIT: ... ERROR\r"
        XCTAssertEqual(parser.parseStatus(busInitError, pid: 0x05), .rejected)
    }

    /// `NO DATA`・負応答 `7F`（`0x78` 後続救済含む）・拒否・不正ヘッダ・空データ長を厳密に分類することを検証します。
    ///
    /// 責務: 無応答やエラー応答が欠損値や正応答へ潰されず、各異常種別へ正確に写像されることを確認します。
    func testClassifiesNoDataNegativeResponseRejectionAndMalformedHeaders() {
        XCTAssertEqual(parser.parseStatus("SEARCHING...\rNO DATA\r", pid: 0x05), .noData)

        XCTAssertEqual(
            parser.parseStatus("7E8 03 7F 02 12 AA AA AA AA\r", pid: 0x05),
            .negativeResponse(.subFunctionNotSupported)
        )
        XCTAssertEqual(
            parser.parseStatus("7E8 03 7F 02 78 AA AA AA AA\r", pid: 0x05),
            .negativeResponse(.responsePending)
        )
        XCTAssertEqual(
            parser.parseStatus("7E8 03 7F 02 78 AA AA AA AA\r7E8 04 42 05 00 7A AA AA AA\r", pid: 0x05),
            .rawPayload([0x7A])
        )

        for keyword in ["?", "CAN ERROR", "UNABLE TO CONNECT", "STOPPED"] {
            XCTAssertEqual(parser.parseStatus("\(keyword)\r", pid: 0x05), .rejected, "keyword: \(keyword)")
        }

        let malformedCases = [
            "",
            "42 0C 00 1A F8\r",      // PID 不一致 (要求 0x05)
            "42 05 01 7A\r",         // フレーム番号不一致 (要求 0x00)
            "41 05 7A\r",            // Service 01 応答の誤混入
            "7E8 03 42 05 00 AA\r",  // データバイト空 (3 バイトのみ)
            "42 05 00\r",            // データバイト空
            "ZZZ NOT HEX\r"          // 破損行
        ]
        for response in malformedCases {
            XCTAssertEqual(parser.parseStatus(response, pid: 0x05), .malformed, "response: \(response)")
        }
    }
}
