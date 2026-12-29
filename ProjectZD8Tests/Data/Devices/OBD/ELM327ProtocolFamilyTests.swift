import XCTest
@testable import ProjectZD8

/// `ELM327ProtocolFamily` の `ATDPN` 応答分類（CAN / 非 CAN / 不明）全分岐を検証します。
final class ELM327ProtocolFamilyTests: XCTestCase {
    /// CAN プロトコル番号（`6`〜`9`、`B`、`C`）および `A` 接頭辞付き自動表記が `.can` に分類されることを検証します。
    ///
    /// 責務: CAN 全番号・自動選択 `A` 付き・小文字・コマンドエコー混在応答が `.can` になることを確認します。
    func testClassifiesAllCANProtocolNumbers() {
        let canResponses = [
            "6", "7", "8", "9", "B", "C",
            "A6", "A7", "A8", "A9", "AB", "AC",
            "a6", "  A8 \r\n", "ATDPN\rA6\r"
        ]
        for response in canResponses {
            XCTAssertEqual(ELM327ProtocolFamily.classify(atdpnResponse: response), .can, "response: \(response)")
            XCTAssertEqual(ELM327ProtocolFamily(atdpnResponse: response), .can, "response: \(response)")
        }
    }

    /// 非 CAN プロトコル番号（`1`〜`5`）および `A1`〜`A5` が `.nonCAN` に分類されることを検証します。
    ///
    /// 責務: ISO 9141-2 / KWP2000 / SAE J1850 相当のプロトコル番号 `1`〜`5` が `.nonCAN` になることを確認します。
    func testClassifiesAllNonCANProtocolNumbers() {
        let nonCANResponses = [
            "1", "2", "3", "4", "5",
            "A1", "A2", "A3", "A4", "A5",
            "ATDPN\ra3\r"
        ]
        for response in nonCANResponses {
            XCTAssertEqual(ELM327ProtocolFamily.classify(atdpnResponse: response), .nonCAN, "response: \(response)")
            XCTAssertEqual(ELM327ProtocolFamily(atdpnResponse: response), .nonCAN, "response: \(response)")
        }
    }

    /// 未検出（`0` / `A0`）・拒否（`?` / `ERROR` / `NO DATA` / `UNABLE`）・不正表現が `.unknown` になることを検証します。
    ///
    /// 責務: 既知プロトコル番号へ解決できないすべての応答が安全に `.unknown` へ分類されることを確認します。
    func testClassifiesUnknownAndRejectedResponses() {
        let unknownResponses = [
            "0", "A0", "?", "ERROR", "NO DATA", "UNABLE TO CONNECT",
            "", "   \r\n", "ATDPN", "B6", "D", "E", "10", "AUTO",
            "ATDPN\r?\r", "ATDPN\rNO DATA\r"
        ]
        for response in unknownResponses {
            XCTAssertEqual(ELM327ProtocolFamily.classify(atdpnResponse: response), .unknown, "response: \(response)")
            XCTAssertEqual(ELM327ProtocolFamily(atdpnResponse: response), .unknown, "response: \(response)")
        }
    }

    /// `SEARCHING...` 等の前置き行に続いて有効番号が返る場合に後続行から正しく判定されることを検証します。
    ///
    /// 責務: 先頭が未確定トークンでも、有効なプロトコル番号行が見つかれば分類できることを確認します。
    func testSkipsNonTokenLinesBeforeProtocolNumber() {
        XCTAssertEqual(ELM327ProtocolFamily.classify(atdpnResponse: "ATDPN\rSEARCHING...\rA6\r"), .can)
        XCTAssertEqual(ELM327ProtocolFamily.classify(atdpnResponse: "ATDPN\rSEARCHING...\r3\r"), .nonCAN)
        XCTAssertEqual(ELM327ProtocolFamily.classify(atdpnResponse: "SEARCHING...\rERROR\rA6\r"), .unknown)
    }
}
