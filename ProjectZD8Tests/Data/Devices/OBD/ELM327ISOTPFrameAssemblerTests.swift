import XCTest
@testable import ProjectZD8

/// `ELM327ISOTPFrameAssembler` の `ATH0`/`ATH1` 単一・マルチフレーム再構成と異常検知を検証します。
final class ELM327ISOTPFrameAssemblerTests: XCTestCase {
    private let assembler = ELM327ISOTPFrameAssembler()

    /// `ATH0` 単一フレームで複数ECUの応答行が連結されず独立メッセージとして返ることを検証します。
    ///
    /// 責務: 同一要求に対する複数ECU行（例: `7E8`/`7E9`）や空白なしHEX行が行単位で分離されることを確認します。
    func testATH0SingleFrameKeepsMultipleECUResponsesSeparate() {
        let response = "SEARCHING...\r41 05 7A\r41 05 7B\r410C1AF8\r"
        let result = assembler.assemble(response)

        XCTAssertEqual(result.messages, [
            .init(canID: nil, payload: [0x41, 0x05, 0x7A]),
            .init(canID: nil, payload: [0x41, 0x05, 0x7B]),
            .init(canID: nil, payload: [0x41, 0x0C, 0x1A, 0xF8])
        ])
        XCTAssertFalse(result.sawNoData)
        XCTAssertFalse(result.sawRejection)
        XCTAssertFalse(result.hasMalformedFrame)
    }

    /// `ATH0` ISO-TPマルチフレームが総長行でパディングを厳密切り詰めし、連番不整合や途切れを検知することを検証します。
    ///
    /// 責務: `009`＋`0:`/`1:` 再構成、連続・途切れ・二重開始時の `hasMalformedFrame` を確認します。
    func testATH0MultiFrameAssemblyAndMalformedSequences() {
        let valid = "009\r0: 62 10 29 01 02 03\r1: 04 05 06 AA AA AA\r"
        let validResult = assembler.assemble(valid)
        XCTAssertEqual(validResult.messages, [
            .init(canID: nil, payload: [0x62, 0x10, 0x29, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06])
        ])
        XCTAssertFalse(validResult.hasMalformedFrame)

        let skippedSequence = "009\r0: 62 10 29 01 02 03\r2: 04 05 06\r"
        let skippedResult = assembler.assemble(skippedSequence)
        XCTAssertTrue(skippedResult.hasMalformedFrame)
        XCTAssertTrue(skippedResult.messages.isEmpty)

        let truncated = "009\r0: 62 10 29 01 02 03\r"
        XCTAssertTrue(assembler.assemble(truncated).hasMalformedFrame)

        let interruptedBySingle = "009\r0: 62 10 29 01 02 03\r41 05 7A\r"
        let interruptedResult = assembler.assemble(interruptedBySingle)
        XCTAssertTrue(interruptedResult.hasMalformedFrame)
        XCTAssertEqual(interruptedResult.messages, [.init(canID: nil, payload: [0x41, 0x05, 0x7A])])
    }

    /// `ATH1` 単一フレームで11bit/29bit CAN ID除去と `SF_DL` に基づくパディング除去を検証します。
    ///
    /// 責務: `SF_DL = 1...7` の厳密切り出しと、範囲外 `SF_DL` や不足バイト長の異常検出を確認します。
    func testATH1SingleFrameStripsCANIDAndPadding() {
        let valid = "7B8 05 62 10 29 FF F0 AA AA\r18DAF110 03 7F 22 31 00 00 00 00\r"
        let result = assembler.assemble(valid)

        XCTAssertEqual(result.messages, [
            .init(canID: 0x7B8, payload: [0x62, 0x10, 0x29, 0xFF, 0xF0]),
            .init(canID: 0x18DA_F110, payload: [0x7F, 0x22, 0x31])
        ])
        XCTAssertFalse(result.hasMalformedFrame)

        let invalidDL = "7B8 08 62 10 29 01 02 03 04\r7B8 00 62 10 29\r"
        let invalidResult = assembler.assemble(invalidDL)
        XCTAssertTrue(invalidResult.hasMalformedFrame)
        XCTAssertTrue(invalidResult.messages.isEmpty)
    }

    /// `ATH1` ISO-TPマルチフレームで複数ECUのインターリーブ受信・ラップアラウンド連番・異常長を検証します。
    ///
    /// 責務: CAN ID別グルーピング、`10 XX` 総長＋`21..2F..20` 連番結合、および連番飛び異常検知を確認します。
    func testATH1MultiFrameInterleavedECUsAndSequenceWrapAround() {
        var lines: [String] = []
        lines.append("7AA 10 70 62 10 1E 01 02 03")
        lines.append("7B8 05 62 10 29 00 10 AA AA")
        // 16進連番 21..2F, 20 で 6 + 16*7 = 118 >= 112 (0x70) バイトを送信
        for seq in 1...16 {
            let pci = 0x20 | (seq & 0x0F)
            let base = UInt8((seq - 1) * 7 + 4)
            lines.append(
                String(
                    format: "7AA %02X %02X %02X %02X %02X %02X %02X %02X",
                    pci, base, base &+ 1, base &+ 2, base &+ 3, base &+ 4, base &+ 5, base &+ 6
                )
            )
        }
        let result = assembler.assemble(lines.joined(separator: "\r"))

        XCTAssertFalse(result.hasMalformedFrame)
        XCTAssertEqual(result.messages.count, 2)
        XCTAssertEqual(result.messages[0], .init(canID: 0x7B8, payload: [0x62, 0x10, 0x29, 0x00, 0x10]))
        XCTAssertEqual(result.messages[1].canID, 0x7AA)
        XCTAssertEqual(result.messages[1].payload.count, 0x70)
        XCTAssertEqual(Array(result.messages[1].payload.prefix(4)), [0x62, 0x10, 0x1E, 0x01])

        let badZeroLength = assembler.assemble("7AA 10 00 62 10 1E\r")
        XCTAssertTrue(badZeroLength.hasMalformedFrame)

        let badSeq = assembler.assemble("7AA 10 0A 62 10 1E 01 02 03\r7AA 22 04 05 06 07 AA AA AA\r")
        XCTAssertTrue(badSeq.hasMalformedFrame)
    }

    /// `NO DATA`・拒否キーワード・`OK`・非HEX行のステータスフラグ判定を検証します。
    ///
    /// 責務: 非フレーム行が適切に `sawNoData` / `sawRejection` / `hasMalformedFrame` へ分類されることを確認します。
    func testStatusAndRejectionLines() {
        let noData = assembler.assemble("SEARCHING...\rNO DATA\r")
        XCTAssertTrue(noData.sawNoData)
        XCTAssertFalse(noData.sawRejection)
        XCTAssertFalse(noData.hasMalformedFrame)

        for keyword in ["?", "CAN ERROR", "UNABLE TO CONNECT", "STOPPED"] {
            let rejected = assembler.assemble("OK\r\(keyword)\r")
            XCTAssertTrue(rejected.sawRejection, "keyword: \(keyword)")
            XCTAssertFalse(rejected.hasMalformedFrame)
        }

        let garbage = assembler.assemble("ZZZ NOT HEX\r")
        XCTAssertTrue(garbage.hasMalformedFrame)
    }
}
