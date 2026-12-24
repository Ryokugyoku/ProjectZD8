import XCTest
@testable import ZD8Domain

/// PID定義式の構文、バイト境界、算術失敗を検証します。
final class OBDPIDFormulaEvaluatorTests: XCTestCase {
    /// 冷却水温の1バイトoffset式を評価します。
    ///
    /// 責務: `A - 40` が一次資料の例と同じ83度を返すことを確認します。
    func testEvaluatesCoolantTemperatureFormula() throws {
        XCTAssertEqual(try OBDPIDFormulaEvaluator().evaluate(makeDefinition(bytes: 1, formula: "A - 40"), bytes: [0x7B]), 83)
    }

    /// 回転数の2バイト式と演算優先順位を評価します。
    ///
    /// 責務: 括弧、乗算、加算、除算が1726 rpmへ評価されることを確認します。
    func testEvaluatesEngineSpeedFormula() throws {
        XCTAssertEqual(try OBDPIDFormulaEvaluator().evaluate(makeDefinition(bytes: 2, formula: "(A * 256 + B) / 4"), bytes: [0x1A, 0xF8]), 1726)
    }

    /// 必要バイト数未満の応答を拒否します。
    ///
    /// 責務: 2バイト定義へ1バイトだけ渡した失敗理由を確認します。
    func testRejectsInsufficientBytes() {
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator().evaluate(makeDefinition(bytes: 2, formula: "A + B"), bytes: [1])) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .insufficientBytes(required: 2, actual: 1))
        }
    }

    /// 存在しない変数参照を拒否します。
    ///
    /// 責務: 1バイト応答に対するB参照が明示的な変数不足になることを確認します。
    func testRejectsUnavailableVariable() {
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator().evaluate(makeDefinition(bytes: 1, formula: "B"), bytes: [1])) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .unavailableVariable("B"))
        }
    }

    /// ゼロ除算を拒否します。
    ///
    /// 責務: 実データにより分母がゼロになる式を有限値へ変換しないことを確認します。
    func testRejectsDivisionByZero() {
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator().evaluate(makeDefinition(bytes: 1, formula: "1 / A"), bytes: [0])) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .divisionByZero)
        }
    }

    /// 任意関数や識別子を許可しません。
    ///
    /// 責務: 制限外の文字列がコードまたは関数として実行されないことを確認します。
    func testRejectsUnsupportedSyntax() {
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator().evaluate(makeDefinition(bytes: 1, formula: "sqrt(A)"), bytes: [4])) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .invalidExpression)
        }
    }

    /// `previewEvaluate` の正常評価・構文エラー・バイト不足・ゼロ除算・範囲外変数を検証します。
    ///
    /// 責務: 例外を投げず `Result<Double, OBDPIDFormulaError>` で成功値と各種失敗理由を返すことを確認します。
    func testPreviewEvaluateCoversSuccessAndFailureCases() {
        let okTwoByte = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "(A * 256 + B) / 4",
            requiredByteCount: 2,
            bytes: [0x1A, 0xF8]
        )
        XCTAssertEqual(okTwoByte, .success(1726.0))

        let okUnaryPlus = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "+A - 10",
            requiredByteCount: 1,
            bytes: [50]
        )
        XCTAssertEqual(okUnaryPlus, .success(40.0))

        let badSyntax = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "sqrt(A)",
            requiredByteCount: 1,
            bytes: [4]
        )
        XCTAssertEqual(badSyntax, .failure(.invalidExpression))

        let invalidByteCount = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "A",
            requiredByteCount: 0,
            bytes: [4]
        )
        XCTAssertEqual(invalidByteCount, .failure(.invalidExpression))

        let insufficient = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "A + B",
            requiredByteCount: 2,
            bytes: [1]
        )
        XCTAssertEqual(insufficient, .failure(.insufficientBytes(required: 2, actual: 1)))

        let divZeroRuntime = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "100 / A",
            requiredByteCount: 1,
            bytes: [0]
        )
        XCTAssertEqual(divZeroRuntime, .failure(.divisionByZero))

        let divZeroStatic = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "1 / 0",
            requiredByteCount: 1,
            bytes: [1]
        )
        XCTAssertEqual(divZeroStatic, .failure(.divisionByZero))

        let outOfRangeVar = OBDPIDFormulaEvaluator.previewEvaluate(
            formula: "A + B",
            requiredByteCount: 1,
            bytes: [1, 2]
        )
        XCTAssertEqual(outOfRangeVar, .failure(.unavailableVariable("B")))

        let nilFormulaDef = OBDPIDDefinition(
            service: 0x01,
            pid: 0x05,
            nameKey: "test",
            requiredByteCount: nil,
            formula: nil,
            unit: "",
            minimumValue: nil,
            maximumValue: nil,
            sourceURI: "test://source",
            revision: 1
        )
        XCTAssertThrowsError(try OBDPIDFormulaEvaluator().evaluate(nilFormulaDef, bytes: [1])) {
            XCTAssertEqual($0 as? OBDPIDFormulaError, .invalidExpression)
        }
    }

    /// テスト対象の式だけを差し替えた定義を生成します。
    ///
    /// 責務: PID式テストへ必要な最小定義を決定的に提供します。
    /// - Parameters:
    ///   - bytes: 必要バイト数。
    ///   - formula: 評価対象式。
    /// - Returns: Service 01 PID 05相当のテスト定義。
    private func makeDefinition(bytes: Int, formula: String) -> OBDPIDDefinition {
        OBDPIDDefinition(service: 1, pid: 5, nameKey: "test", requiredByteCount: bytes, formula: formula, unit: "u", minimumValue: nil, maximumValue: nil, sourceURI: "test://source", revision: 1)
    }
}
