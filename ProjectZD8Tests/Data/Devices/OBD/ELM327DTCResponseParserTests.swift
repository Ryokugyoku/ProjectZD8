import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ELM327DTCResponseParser` の CAN / 非 CAN / 複数 ECU / `0x78` / 異常分類を検証します。
final class ELM327DTCResponseParserTests: XCTestCase {
    private let parser = ELM327DTCResponseParser()

    /// CAN `ATH1` / `ATH0` 単一フレームで Service 03 / 07 / 0A と確定 0 件応答が正しく解析されることを検証します。
    ///
    /// 責務: `ecuCanID` 保持・非保持、`0x43`/`0x47`/`0x4A` 応答、および確定 0 件応答の区別を確認します。
    func testParsesCANSingleFrameConfirmedPendingPermanentAndConfirmedZero() {
        let confirmedATH1 = parser.parse("7E8 06 43 02 03 01 04 20 AA\r", kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(confirmedATH1.partialFailures, [])
        XCTAssertEqual(confirmedATH1.codes, [
            DiagnosticTroubleCode(code: "P0301", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x03, 0x01], ecuCanID: 0x7E8),
            DiagnosticTroubleCode(code: "P0420", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x04, 0x20], ecuCanID: 0x7E8)
        ])

        let pendingATH0 = parser.parse("47 01 11 23 00 00\r", kind: .pending, protocolFamily: .can)
        XCTAssertEqual(pendingATH0.codes, [
            DiagnosticTroubleCode(code: "P1123", kind: .pending, system: .powertrain, isStandardSAEJ2012: false, rawBytes: [0x11, 0x23], ecuCanID: nil)
        ])

        let permanentATH1 = parser.parse("7E8 04 4A 01 C1 00 AA AA AA\r", kind: .permanent, protocolFamily: .can)
        XCTAssertEqual(permanentATH1.codes, [
            DiagnosticTroubleCode(code: "U0100", kind: .permanent, system: .network, isStandardSAEJ2012: true, rawBytes: [0xC1, 0x00], ecuCanID: 0x7E8)
        ])

        XCTAssertEqual(
            parser.parse("7E8 02 43 00 AA AA AA AA AA\r", kind: .confirmed, protocolFamily: .can),
            .responded(codes: [], partialFailures: [])
        )
        XCTAssertEqual(
            parser.parse("43 00 00 00\r", kind: .confirmed, protocolFamily: .can),
            .responded(codes: [], partialFailures: [])
        )
    }

    /// CAN `ATH1` / `ATH0` マルチフレーム（ISO-TP）で 3 件以上の DTC が結合・デコードされることを検証します。
    ///
    /// 責務: `10 XX` / `21..` および `008`＋`0:`/`1:` の再構成と `0x0000` パディング除外を確認します。
    func testParsesCANMultiFrameResponsesAndExcludesZeroPadding() {
        let ath1Multi = "7E8 10 08 43 03 03 01 04 20\r7E8 21 11 23 AA AA AA AA AA\r"
        let ath1Outcome = parser.parse(ath1Multi, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(ath1Outcome.codes.map(\.code), ["P0301", "P0420", "P1123"])
        XCTAssertEqual(ath1Outcome.codes.map(\.ecuCanID), [0x7E8, 0x7E8, 0x7E8])
        XCTAssertEqual(ath1Outcome.partialFailures, [])

        let ath0Multi = "008\r0: 43 03 03 01 04 20\r1: C1 00 AA AA AA AA\r"
        let ath0Outcome = parser.parse(ath0Multi, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(ath0Outcome.codes.map(\.code), ["P0301", "P0420", "U0100"])

        let paddedOutcome = parser.parse("7E8 06 43 01 00 00 03 01 AA\r", kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(paddedOutcome.codes.map(\.code), ["P0301"])
    }

    /// CAN 応答の宣言件数不一致・奇数余りバイト・1 バイト長不足が `.malformed` になることを検証します。
    ///
    /// 責務: 宣言件数より不足・過剰・`0x0000` のみ・奇数バイト長の矛盾を `.malformed` として検知することを確認します。
    func testDetectsCANCountMismatchesAndOddByteLengthAsMalformed() {
        let malformedResponses = [
            "7E8 04 43 02 03 01 AA AA AA\r", // 宣言 2 件に対して実 1 件
            "7E8 04 43 00 03 01 AA AA AA\r", // 宣言 0 件なのに非ゼロ DTC あり
            "7E8 04 43 01 00 00 AA AA AA\r", // 宣言 1 件なのに 0x0000 のみ
            "7E8 05 43 01 03 01 FF AA AA\r", // データ部が奇数バイト（3 バイト）
            "7E8 01 43 AA AA AA AA AA AA\r"  // 件数バイト欠落
        ]
        for response in malformedResponses {
            XCTAssertEqual(
                parser.parse(response, kind: .confirmed, protocolFamily: .can),
                .malformed,
                "malformed となるべき応答: \(response)"
            )
        }
    }

    /// 複数 ECU 混在応答で正応答コードを捨てず、一部 ECU の `7F`・破損・拒否を `partialFailures` に記録することを検証します。
    ///
    /// 責務: `7E8` 正応答＋`7E9` 負応答/破損/拒否で、コード保持と部分失敗記録の両立を確認します。
    func testPreservesPositiveCodesAndRecordsPartialECUFailures() {
        let mixedNegative = "7E8 04 43 01 03 01 AA AA AA\r7E9 03 7F 03 11 AA AA AA AA\r"
        let negativeOutcome = parser.parse(mixedNegative, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(negativeOutcome.codes.map(\.code), ["P0301"])
        XCTAssertEqual(negativeOutcome.partialFailures, [
            DiagnosticECUFailure(canID: 0x7E9, reason: .negativeResponse(.serviceNotSupported))
        ])

        let mixedMalformed = "7E8 04 43 01 03 01 AA AA AA\r7EA 04 43 02 04 20 AA AA AA\r"
        let malformedOutcome = parser.parse(mixedMalformed, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(malformedOutcome.codes.map(\.code), ["P0301"])
        XCTAssertEqual(malformedOutcome.partialFailures, [
            DiagnosticECUFailure(canID: 0x7EA, reason: .malformed)
        ])

        let mixedRejection = "7E8 04 43 01 03 01 AA AA AA\rCAN ERROR\r"
        let rejectionOutcome = parser.parse(mixedRejection, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(rejectionOutcome.codes.map(\.code), ["P0301"])
        XCTAssertEqual(rejectionOutcome.partialFailures, [
            DiagnosticECUFailure(canID: nil, reason: .rejected)
        ])
    }

    /// `0x78`（Response Pending）後に同一 ECU が正応答すれば救済し、未解決 ECU 分のみ失敗記録することを検証します。
    ///
    /// 責務: `ATH1` 同一 CAN ID 救済、`ATH0` 匿名救済、別 ECU 未解決残存、および全 ECU `0x78` のみを検証します。
    func testHandlesResponsePendingRecoveryAndUnresolvedPending() {
        let recoveredSameECU = "7E8 03 7F 03 78 AA AA AA AA\r7E8 04 43 01 03 01 AA AA AA\r"
        let recoveredOutcome = parser.parse(recoveredSameECU, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(recoveredOutcome, .responded(codes: [
            DiagnosticTroubleCode(code: "P0301", kind: .confirmed, system: .powertrain, isStandardSAEJ2012: true, rawBytes: [0x03, 0x01], ecuCanID: 0x7E8)
        ], partialFailures: []))

        let recoveredATH0 = "7F 03 78\r43 01 04 20\r"
        let recoveredATH0Outcome = parser.parse(recoveredATH0, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(recoveredATH0Outcome.codes.map(\.code), ["P0420"])
        XCTAssertEqual(recoveredATH0Outcome.partialFailures, [])

        let unresolvedOtherECU = "7E9 03 7F 03 78 AA AA AA AA\r7E8 04 43 01 03 01 AA AA AA\r"
        let unresolvedOutcome = parser.parse(unresolvedOtherECU, kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(unresolvedOutcome.codes.map(\.code), ["P0301"])
        XCTAssertEqual(unresolvedOutcome.partialFailures, [
            DiagnosticECUFailure(canID: 0x7E9, reason: .negativeResponse(.responsePending))
        ])

        XCTAssertEqual(
            parser.parse("7E8 03 7F 03 78 AA AA AA AA\r", kind: .confirmed, protocolFamily: .can),
            .negativeResponse(.responsePending)
        )
    }

    /// 非 CAN 応答（件数バイトなし・`BUS INIT: ... OK`・複数行・連続 HEX・奇数余り）の解析を検証します。
    ///
    /// 責務: 非 CAN 複数行応答の結合、`0x0000` 除外、`BUS INIT: ... ERROR` の拒否判定、および奇数長異常を確認します。
    func testParsesNonCANResponsesWithBusInitOKAndDetectsErrors() {
        let multiLine = "BUS INIT: ... OK\rSEARCHING...\rOK\r43 03 01 04 20\r43 11 23 00 00\r"
        let outcome = parser.parse(multiLine, kind: .confirmed, protocolFamily: .nonCAN)
        XCTAssertEqual(outcome.codes.map(\.code), ["P0301", "P0420", "P1123"])
        XCTAssertEqual(outcome.partialFailures, [])

        let compactHex = parser.parse("430301\r", kind: .confirmed, protocolFamily: .nonCAN)
        XCTAssertEqual(compactHex.codes.map(\.code), ["P0301"])

        XCTAssertEqual(
            parser.parse("43 03 01 FF\r", kind: .confirmed, protocolFamily: .nonCAN),
            .malformed
        )
        XCTAssertEqual(
            parser.parse("ZZZ\r", kind: .confirmed, protocolFamily: .nonCAN),
            .malformed
        )
        XCTAssertEqual(
            parser.parse("BUS INIT: ... ERROR\r", kind: .confirmed, protocolFamily: .nonCAN),
            .rejected
        )
        XCTAssertEqual(
            parser.parse("NO DATA\r", kind: .confirmed, protocolFamily: .nonCAN),
            .noData
        )
    }

    /// `NO DATA`・負応答 `7F`・拒否・空文字が「確定 0 件（`.responded([])`）」へ隠蔽されないことを検証します。
    ///
    /// 責務: 各種異常応答が `.noData` / `.negativeResponse` / `.rejected` / `.malformed` として明示返却されることを確認します。
    func testDoesNotMaskErrorsOrNoDataAsZeroCodes() {
        let noData = parser.parse("SEARCHING...\rNO DATA\r", kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(noData, .noData)
        XCTAssertFalse(noData.isResponded)

        let negative = parser.parse("7E8 03 7F 03 12 AA AA AA AA\r", kind: .confirmed, protocolFamily: .can)
        XCTAssertEqual(negative, .negativeResponse(.subFunctionNotSupported))
        XCTAssertFalse(negative.isResponded)

        for keyword in ["UNABLE TO CONNECT", "CAN ERROR", "?", "BUFFER FULL"] {
            let rejected = parser.parse("\(keyword)\r", kind: .confirmed, protocolFamily: .can)
            XCTAssertEqual(rejected, .rejected, "keyword: \(keyword)")
            XCTAssertFalse(rejected.isResponded)
        }

        XCTAssertEqual(parser.parse("", kind: .confirmed, protocolFamily: .can), .malformed)
    }

    /// `.unknown` プロトコル時に応答書式から非 CAN / CAN を自動フォールバック判定することを検証します。
    ///
    /// 責務: `BUS INIT: ... OK` や件数なし奇数バイト行は非 CAN、CAN ヘッダ行は CAN として解析されることを確認します。
    func testResolvesUnknownProtocolFamilyFromResponseShape() {
        let nonCANWithInit = parser.parse("BUS INIT: ... OK\r43 03 01\r", kind: .confirmed, protocolFamily: .unknown)
        XCTAssertEqual(nonCANWithInit.codes.map(\.code), ["P0301"])

        let nonCANOddRow = parser.parse("43 03 01\r", kind: .confirmed, protocolFamily: .unknown)
        XCTAssertEqual(nonCANOddRow.codes.map(\.code), ["P0301"])

        let canWithHeader = parser.parse("7E8 04 43 01 03 01 AA AA AA\r", kind: .confirmed, protocolFamily: .unknown)
        XCTAssertEqual(canWithHeader.codes.map(\.code), ["P0301"])
        XCTAssertEqual(canWithHeader.codes.first?.ecuCanID, 0x7E8)
    }
}
