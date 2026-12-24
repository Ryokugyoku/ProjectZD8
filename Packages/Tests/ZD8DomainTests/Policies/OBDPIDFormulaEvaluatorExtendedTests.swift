import XCTest
@testable import ZD8Domain

/// `OBDPIDFormulaEvaluator` の拡張関数・ビット演算・DoS上限・静的検証を検証します。
final class OBDPIDFormulaEvaluatorExtendedTests: XCTestCase {
    private let evaluator = OBDPIDFormulaEvaluator()

    /// 符号付き・マルチバイト・エンディアン変換関数（`s8`, `u16`, `s16`, `u16le`, `s16le`, `u32`, `s32`）を検証します。
    ///
    /// 責務: 2の補数負値・境界値・ビッグ/リトルエンディアン結合が仕様通りの数値を返すことを確認します。
    func testSignedAndMultibyteFunctions() throws {
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "s8(A)"), bytes: [0xFF]), -1)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "s8(A)"), bytes: [0x80]), -128)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "s8(A)"), bytes: [0x7F]), 127)

        XCTAssertEqual(try evaluator.evaluate(makeDef(2, "u16(A, B)"), bytes: [0x12, 0x34]), 0x1234)
        XCTAssertEqual(try evaluator.evaluate(makeDef(2, "s16(A, B)"), bytes: [0xFF, 0xFE]), -2)
        XCTAssertEqual(try evaluator.evaluate(makeDef(2, "s16(A, B)"), bytes: [0x80, 0x00]), -32_768)
        XCTAssertEqual(try evaluator.evaluate(makeDef(2, "u16le(A, B)"), bytes: [0x34, 0x12]), 0x1234)
        XCTAssertEqual(try evaluator.evaluate(makeDef(2, "s16le(A, B)"), bytes: [0xFE, 0xFF]), -2)

        XCTAssertEqual(
            try evaluator.evaluate(makeDef(4, "u32(A, B, C, D)"), bytes: [0x80, 0x00, 0x00, 0x01]),
            Double(UInt32(0x8000_0001))
        )
        XCTAssertEqual(
            try evaluator.evaluate(makeDef(4, "s32(A, B, C, D)"), bytes: [0xFF, 0xFF, 0xFF, 0xF6]),
            -10
        )
    }

    /// `bit` / `bits` 関数およびビット演算子（`&`, `|`, `<<`, `>>`）の正常値と優先順位を検証します。
    ///
    /// 責務: ビット抽出・マスク・シフトが標準整数優先順位で評価されることを確認します。
    func testBitExtractionAndBitwiseOperators() throws {
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "bit(A, 0)"), bytes: [0xFF]), 1)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "bit(A, 0)"), bytes: [0xFE]), 0)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "bit(A, 7)"), bytes: [0x80]), 1)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "bits(A, 7, 4)"), bytes: [0xA5]), 0x0A)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "bits(A, 3, 0)"), bytes: [0xA5]), 0x05)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "bits(A, 7, 0)"), bytes: [0xC3]), 0xC3)

        XCTAssertEqual(try evaluator.evaluate(makeDef(2, "(A << 8) | B"), bytes: [0x01, 0x20]), 0x0120)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "(A & 15) >> 1"), bytes: [0x2E]), 7)
    }

    /// DoS上限（式長256・再帰深度16・トークン数64）の境界値を検証します。
    ///
    /// 責務: 上限以内は受理し、1つでも超過した入力は `.invalidExpression` で拒否することを確認します。
    func testDoSLimitsAtBoundaries() throws {
        let valid256 = "A" + String(repeating: " ", count: 255)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, valid256), bytes: [7]), 7)

        let over256 = "A" + String(repeating: " ", count: 256)
        assertInvalid(over256, byteCount: 1, bytes: [7])

        let depth16 = String(repeating: "(", count: 15) + "A" + String(repeating: ")", count: 15)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, depth16), bytes: [9]), 9)

        let depth17 = String(repeating: "(", count: 16) + "A" + String(repeating: ")", count: 16)
        assertInvalid(depth17, byteCount: 1, bytes: [9])

        // 32個の "A +" (64トークンは "A" + "+ A" * 31 = 63トークン) と 65トークン超過
        let tokens63 = "A" + String(repeating: " + A", count: 31)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, tokens63), bytes: [1]), 32)
        let tokens65 = "A" + String(repeating: " + A", count: 32)
        assertInvalid(tokens65, byteCount: 1, bytes: [1])
    }

    /// 整数ドメイン違反、定数シフト強制、識別子部分一致禁止、範囲外バイト参照を検証します。
    ///
    /// 責務: 不正なビット演算・未許可識別子・誤引数数が確実に `.invalidExpression` で拒否されることを確認します。
    func testRejectsBitwiseDomainViolationsAndPartialIdentifiers() {
        assertInvalid("A & 1.5", byteCount: 1, bytes: [3])
        assertInvalid("(-1) & 1", byteCount: 1, bytes: [3])
        assertInvalid("A << B", byteCount: 2, bytes: [1, 2])
        assertInvalid("A << 32", byteCount: 1, bytes: [1])
        assertInvalid("A >> -1", byteCount: 1, bytes: [1])
        assertInvalid("bit(A, B)", byteCount: 2, bytes: [1, 0])
        assertInvalid("bit(A, 8)", byteCount: 1, bytes: [1])
        assertInvalid("bits(A, 2, 5)", byteCount: 1, bytes: [1])
        assertInvalid("s8A(1)", byteCount: 1, bytes: [1])
        assertInvalid("s8", byteCount: 1, bytes: [1])
        assertInvalid("s16(A)", byteCount: 2, bytes: [1, 2])
        assertInvalid("s8(300)", byteCount: 1, bytes: [1])
    }

    /// 静的検証 API `OBDPIDFormulaEvaluator.validate(_:requiredByteCount:)` の通過・拒否境界を検証します。
    ///
    /// 責務: 変数除算を通過させつつ、定数ゼロ除算・バイト数超過変数・不正シフトを事前検出することを確認します。
    func testStaticValidateChecksVariablesConstantZeroDivisionAndByteCount() throws {
        try OBDPIDFormulaEvaluator.validate("s16(A, B) / 10", requiredByteCount: 2)
        try OBDPIDFormulaEvaluator.validate("1 / A", requiredByteCount: 1)
        try OBDPIDFormulaEvaluator.validate("bit(A, 0)", requiredByteCount: 1)

        XCTAssertThrowsError(try OBDPIDFormulaEvaluator.validate("A", requiredByteCount: 0)) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .invalidExpression)
        }
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator.validate("A", requiredByteCount: 9)) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .invalidExpression)
        }
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator.validate("1 / (2 - 2)", requiredByteCount: 1)) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .divisionByZero)
        }
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator.validate("s16(A, C)", requiredByteCount: 2)) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .unavailableVariable("C"))
        }
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator.validate("A << B", requiredByteCount: 2)) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .invalidExpression)
        }
    }

    /// 科学技術表記リテラルの正常系・構文異常系・乗算オーバーフローを検証します。
    ///
    /// 責務: 有限な指数表記を受理しつつ、不完全指数・単体非有限リテラルを拒否し、演算オーバーフローで `.nonFiniteResult` となることを確認します。
    func testScientificNotationLiteralsAndOverflow() throws {
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "1.5e-3"), bytes: [1]), 0.0015, accuracy: 1e-12)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "1E2"), bytes: [1]), 100)
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, "2.5e+2"), bytes: [1]), 250)

        assertInvalid("1e", byteCount: 1, bytes: [1])
        assertInvalid("1e+", byteCount: 1, bytes: [1])
        assertInvalid("1e-", byteCount: 1, bytes: [1])
        assertInvalid("1e999", byteCount: 1, bytes: [1])
        assertInvalid(".e2", byteCount: 1, bytes: [1])

        XCTAssertThrowsError(try evaluator.evaluate(makeDef(1, "1e200 * 1e200"), bytes: [1])) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .nonFiniteResult)
        }
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator.validate("1e200 * 1e200", requiredByteCount: 1)) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .nonFiniteResult)
        }

        // 単項符号ネスト深度 16 受理 / 17 拒否境界
        let unary15 = String(repeating: "-", count: 15) + "A"
        XCTAssertEqual(try evaluator.evaluate(makeDef(1, unary15), bytes: [3]), -3)
        let unary16 = String(repeating: "-", count: 16) + "A"
        assertInvalid(unary16, byteCount: 1, bytes: [3])
    }

    private func assertInvalid(_ formula: String, byteCount: Int, bytes: [UInt8], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(
            try evaluator.evaluate(makeDef(byteCount, formula), bytes: bytes),
            file: file,
            line: line
        ) { error in
            XCTAssertEqual(error as? OBDPIDFormulaError, .invalidExpression, file: file, line: line)
        }
    }

    private func makeDef(_ bytes: Int, _ formula: String) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: "ZD8",
            nameKey: "test.formula",
            requiredByteCount: bytes,
            formula: formula,
            unit: "u",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "projectzd8://test",
            revision: 1
        )
    }
}
