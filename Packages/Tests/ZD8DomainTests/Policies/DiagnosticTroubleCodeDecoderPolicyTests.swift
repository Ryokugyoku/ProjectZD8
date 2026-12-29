import XCTest
@testable import ZD8Domain

/// `DiagnosticTroubleCodeDecoderPolicy` と関連値型の SAE J2012 デコード規則・厳格標準境界を検証します。
final class DiagnosticTroubleCodeDecoderPolicyTests: XCTestCase {
    private let policy = DiagnosticTroubleCodeDecoderPolicy()

    /// `0x0000` パディングおよび不正長バイト列がデコード対象から除外されることを検証します。
    ///
    /// 責務: `0x0000` が `P0000` として返されず、`rawBytes` 長が 2 以外の入力も `nil` になることを確認します。
    func testExcludesZeroPaddingAndInvalidByteLengths() {
        XCTAssertNil(policy.decode(highByte: 0x00, lowByte: 0x00, kind: .confirmed))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.decode(highByte: 0x00, lowByte: 0x00, kind: .pending))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.decode(rawBytes: [0x00, 0x00], kind: .permanent))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.decode(rawBytes: [], kind: .confirmed))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.decode(rawBytes: [0x03], kind: .confirmed))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.decode(rawBytes: [0x03, 0x01, 0x00], kind: .confirmed))
        XCTAssertNil(policy.decodeCodeString(highByte: 0x00, lowByte: 0x00))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.decodeCodeString(highByte: 0x00, lowByte: 0x00))
        XCTAssertFalse(policy.isStandardSAEJ2012(code: "P0000"))
    }

    /// 上位 2 ビットから 4 系統（P / C / B / U）と 16 進ニブルが正確にデコードされることを検証します。
    ///
    /// 責務: P/C/B/U の各系統、16 進 A〜F ニブル、種別、および `ecuCanID` の保持を確認します。
    func testDecodesAllFourSystemsAndHexNibbles() throws {
        let powertrain = try XCTUnwrap(
            policy.decode(highByte: 0x03, lowByte: 0x01, kind: .confirmed, ecuCanID: 0x7E8)
        )
        XCTAssertEqual(powertrain.code, "P0301")
        XCTAssertEqual(powertrain.kind, .confirmed)
        XCTAssertEqual(powertrain.system, .powertrain)
        XCTAssertTrue(powertrain.isStandardSAEJ2012)
        XCTAssertEqual(powertrain.rawBytes, [0x03, 0x01])
        XCTAssertEqual(powertrain.ecuCanID, 0x7E8)

        let chassis = try XCTUnwrap(
            DiagnosticTroubleCodeDecoderPolicy.decode(rawBytes: [0x41, 0x2A], kind: .pending)
        )
        XCTAssertEqual(chassis.code, "C012A")
        XCTAssertEqual(chassis.system, .chassis)
        XCTAssertTrue(chassis.isStandardSAEJ2012)
        XCTAssertNil(chassis.ecuCanID)

        let body = try XCTUnwrap(
            DiagnosticTroubleCodeDecoderPolicy.decode(highByte: 0x80, lowByte: 0x10, kind: .permanent)
        )
        XCTAssertEqual(body.code, "B0010")
        XCTAssertEqual(body.system, .body)
        XCTAssertTrue(body.isStandardSAEJ2012)

        let network = try XCTUnwrap(
            DiagnosticTroubleCodeDecoderPolicy.decode(highByte: 0xC1, lowByte: 0xBF, kind: .confirmed)
        )
        XCTAssertEqual(network.code, "U01BF")
        XCTAssertEqual(network.system, .network)
        XCTAssertTrue(network.isStandardSAEJ2012)

        XCTAssertEqual(policy.decodeCodeString(highByte: 0x0A, lowByte: 0xBC), "P0ABC")
    }

    /// SAE J2012 一次規格境界に基づき `P0` / `P2` / `P34-P39` / `C0` / `B0` / `U0` のみが標準と判定されることを検証します。
    ///
    /// 責務: 標準汎用境界の最小値・最大値と、`P1`/`P30-33`/`P3A-3F`/`C1-3`/`B1-3`/`U1-3` のメーカー固有境界を確認します。
    func testStrictStandardSAEJ2012Boundaries() {
        let standardCodes = [
            "P0001", "P0301", "P0FFF",
            "P2000", "P2138", "P2FFF",
            "P3400", "P34FF", "P3600", "P3900", "P39FF",
            "C0001", "C0035", "C0FFF",
            "B0001", "B0FFF",
            "U0001", "U0100", "U0FFF",
            "p0301", "p34ab"
        ]
        for code in standardCodes {
            XCTAssertTrue(DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: code), "標準判定されるべきコード: \(code)")
        }

        let manufacturerSpecificOrReservedCodes = [
            "P0000",
            "P1000", "P1123", "P1FFF",
            "P3000", "P33FF",
            "P3A00", "P3FFF",
            "C1000", "C2000", "C3000",
            "B1000", "B2000", "B3000",
            "U1000", "U2000", "U3000"
        ]
        for code in manufacturerSpecificOrReservedCodes {
            XCTAssertFalse(
                DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: code),
                "メーカー固有・予約領域として非標準判定されるべきコード: \(code)"
            )
        }
    }

    /// バイトデコード時の `isStandardSAEJ2012` フラグが `P2` / `P34-39` / `P1` / `P30-33` / `P3A-3F` で厳密に分岐することを検証します。
    ///
    /// 責務: 生バイト入力の境界値（`0x20`、`0x33`、`0x34`、`0x39`、`0x3A`、`0x11`、`0x51`）で標準フラグが正しいことを確認します。
    func testDecodedByteBoundariesForStandardVsManufacturerSpecific() throws {
        let cases: [(high: UInt8, low: UInt8, expectedCode: String, expectedStandard: Bool)] = [
            (0x20, 0x00, "P2000", true),
            (0x33, 0xFF, "P33FF", false),
            (0x34, 0x00, "P3400", true),
            (0x39, 0xFF, "P39FF", true),
            (0x3A, 0x00, "P3A00", false),
            (0x11, 0x23, "P1123", false),
            (0x51, 0x00, "C1100", false),
            (0x92, 0x00, "B1200", false),
            (0xD1, 0x00, "U1100", false)
        ]

        for item in cases {
            let decoded = try XCTUnwrap(
                DiagnosticTroubleCodeDecoderPolicy.decode(highByte: item.high, lowByte: item.low, kind: .confirmed)
            )
            XCTAssertEqual(decoded.code, item.expectedCode)
            XCTAssertEqual(decoded.isStandardSAEJ2012, item.expectedStandard, "コード \(item.expectedCode)")
        }
    }

    /// 不正文字列形式に対する `isStandardSAEJ2012` と `system(of:)` の境界動作を検証します。
    ///
    /// 責務: 桁数不足・過剰・不正接頭辞・非16進文字が安全に拒否されることを確認します。
    func testMalformedCodeStringsAndSystemExtraction() {
        let invalidStrings = ["", "P030", "P03012", "X0301", "P4000", "P0G00", "P030Z", "P03 1"]
        for value in invalidStrings {
            XCTAssertFalse(DiagnosticTroubleCodeDecoderPolicy.isStandardSAEJ2012(code: value), "不正コード: \(value)")
        }

        XCTAssertEqual(DiagnosticTroubleCodeDecoderPolicy.system(of: "p0301"), .powertrain)
        XCTAssertEqual(DiagnosticTroubleCodeDecoderPolicy.system(of: "c0035"), .chassis)
        XCTAssertEqual(DiagnosticTroubleCodeDecoderPolicy.system(of: "b0001"), .body)
        XCTAssertEqual(DiagnosticTroubleCodeDecoderPolicy.system(of: "u0100"), .network)
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.system(of: ""))
        XCTAssertNil(DiagnosticTroubleCodeDecoderPolicy.system(of: "X0301"))
    }

    /// `DiagnosticTroubleCodeKind` と `DiagnosticTroubleCodeSystem` のバイト変換境界を検証します。
    ///
    /// 責務: Service 03/07/0A の往復変換、Service 04 等の拒否、および系統ビット `0...3` 範囲外拒否を確認します。
    func testKindAndSystemByteConversions() {
        XCTAssertEqual(DiagnosticTroubleCodeKind.confirmed.requestServiceByte, 0x03)
        XCTAssertEqual(DiagnosticTroubleCodeKind.confirmed.responseServiceByte, 0x43)
        XCTAssertEqual(DiagnosticTroubleCodeKind.confirmed.commandText, "03")
        XCTAssertEqual(DiagnosticTroubleCodeKind.pending.requestServiceByte, 0x07)
        XCTAssertEqual(DiagnosticTroubleCodeKind.pending.responseServiceByte, 0x47)
        XCTAssertEqual(DiagnosticTroubleCodeKind.pending.commandText, "07")
        XCTAssertEqual(DiagnosticTroubleCodeKind.permanent.requestServiceByte, 0x0A)
        XCTAssertEqual(DiagnosticTroubleCodeKind.permanent.responseServiceByte, 0x4A)
        XCTAssertEqual(DiagnosticTroubleCodeKind.permanent.commandText, "0A")

        for kind in DiagnosticTroubleCodeKind.allCases {
            XCTAssertEqual(DiagnosticTroubleCodeKind(requestServiceByte: kind.requestServiceByte), kind)
            XCTAssertEqual(DiagnosticTroubleCodeKind(responseServiceByte: kind.responseServiceByte), kind)
        }
        XCTAssertNil(DiagnosticTroubleCodeKind(requestServiceByte: 0x04))
        XCTAssertNil(DiagnosticTroubleCodeKind(responseServiceByte: 0x44))

        XCTAssertEqual(DiagnosticTroubleCodeSystem(categoryBits: 0), .powertrain)
        XCTAssertEqual(DiagnosticTroubleCodeSystem(categoryBits: 1), .chassis)
        XCTAssertEqual(DiagnosticTroubleCodeSystem(categoryBits: 2), .body)
        XCTAssertEqual(DiagnosticTroubleCodeSystem(categoryBits: 3), .network)
        XCTAssertNil(DiagnosticTroubleCodeSystem(categoryBits: 4))
    }
}
