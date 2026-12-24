import Foundation

/// 保存された制限付きPID数式を応答バイトへ適用・静的検証します。
nonisolated public struct OBDPIDFormulaEvaluator: Sendable {
    /// 許可する最大数式文字数です（DoS防止上限）。
    public static let maxFormulaLength = 256
    /// 許可する最大再帰ネスト深度です（DoS防止上限）。
    public static let maxRecursionDepth = 16
    /// 許可する最大トークン数です（DoS防止上限）。
    public static let maxTokenCount = 64

    /// PID定義の数式を指定バイト列で評価します。
    ///
    /// 責務: 1件の検証対象PID式を副作用なく有限数値へ変換します。
    /// - Parameters:
    ///   - definition: 評価する変換式と必要バイト数を持つPID定義。
    ///   - bytes: OBD応答からServiceとPIDを除いた未加工データバイト。
    /// - Returns: 定義式を適用した有限数値。
    /// - Throws: バイト不足、不正構文、未提供変数、ゼロ除算、非有限結果の場合は `OBDPIDFormulaError`。
    public func evaluate(_ definition: OBDPIDDefinition, bytes: [UInt8]) throws -> Double {
        guard let requiredByteCount = definition.requiredByteCount,
              let formula = definition.formula else {
            throw OBDPIDFormulaError.invalidExpression
        }
        return try Self.evaluateFormula(formula, requiredByteCount: requiredByteCount, bytes: bytes)
    }

    /// DB保存を伴わない数式編集・試行錯誤プレビュー用に任意の数式とバイト列を評価します。
    ///
    /// 責務: 事前静的検証（`validate`）と実バイト評価を一貫実行し、例外を投げずに `Result` として返します。
    /// - Parameters:
    ///   - formula: 評価対象の制限付き数式文字列。
    ///   - requiredByteCount: 宣言された必要バイト数（`1...8`）。
    ///   - bytes: プレビュー入力のデータバイト列。
    /// - Returns: 有限の計算結果、または `OBDPIDFormulaError`。
    public static func previewEvaluate(
        formula: String,
        requiredByteCount: Int,
        bytes: [UInt8]
    ) -> Result<Double, OBDPIDFormulaError> {
        do {
            try validate(formula, requiredByteCount: requiredByteCount)
            let value = try evaluateFormula(formula, requiredByteCount: requiredByteCount, bytes: bytes)
            return .success(value)
        } catch let error as OBDPIDFormulaError {
            return .failure(error)
        } catch {
            return .failure(.invalidExpression)
        }
    }

    /// 必要バイト数と数式を指定して副作用なく数値を評価します。
    ///
    /// 責務: バイト数不足・トークン化・再帰下降評価・有限値検証を共通実行します。
    private static func evaluateFormula(
        _ formula: String,
        requiredByteCount: Int,
        bytes: [UInt8]
    ) throws -> Double {
        guard bytes.count >= requiredByteCount else {
            throw OBDPIDFormulaError.insufficientBytes(
                required: requiredByteCount,
                actual: bytes.count
            )
        }
        let tokens = try OBDPIDFormulaTokenizer.tokenize(
            formula,
            maxLength: maxFormulaLength,
            maxTokens: maxTokenCount
        )
        var parser = Parser(tokens: tokens, mode: .evaluate(bytes: bytes))
        let result = try parser.parse()
        guard result.value.isFinite else { throw OBDPIDFormulaError.nonFiniteResult }
        return result.value
    }

    /// PID数式の構文・DoS上限・バイト参照範囲・定数ゼロ除算を静的検証します。
    ///
    /// 責務: 外部入力（Public DB 等）から取り込む数式が安全かつ評価可能な契約を満たすことを実行前に保証します。
    /// - Parameters:
    ///   - formula: 検証対象の制限付き数式文字列。
    ///   - requiredByteCount: 宣言された必要バイト数（`1...8`）。
    /// - Throws: 構文不正、DoS上限超過、宣言バイト範囲外の変数参照、または定数ゼロ除算時は `OBDPIDFormulaError`。
    public static func validate(_ formula: String, requiredByteCount: Int) throws {
        guard (1...8).contains(requiredByteCount) else {
            throw OBDPIDFormulaError.invalidExpression
        }
        let tokens = try OBDPIDFormulaTokenizer.tokenize(
            formula,
            maxLength: maxFormulaLength,
            maxTokens: maxTokenCount
        )
        var parser = Parser(tokens: tokens, mode: .validate(requiredByteCount: requiredByteCount))
        _ = try parser.parse()
    }

    /// `OBDPIDFormulaEvaluator` を生成します。
    ///
    /// 責務: 既定状態の `OBDPIDFormulaEvaluator` インスタンスを生成します。
    public init() {}
}

/// PID式の許可済みトークン列を再帰下降で解析・評価します。
nonisolated private struct Parser {
    /// 実行時評価モードと静的検証モードの切り替えです。
    enum Mode {
        case evaluate(bytes: [UInt8])
        case validate(requiredByteCount: Int)
    }

    /// 字句解析済みトークン列です。
    private let tokens: [OBDPIDFormulaToken]
    /// 評価または静的検証モードです。
    private let mode: Mode
    /// 次に読み取るトークン位置です。
    private var index = 0

    /// トークン列とモードを指定してパーサーを生成します。
    ///
    /// 責務: 1件の式解析に必要なトークン列と動作モードを初期化します。
    init(tokens: [OBDPIDFormulaToken], mode: Mode) {
        self.tokens = tokens
        self.mode = mode
    }

    /// 式全体を解析し、末尾までトークンを消費した値を返します。
    ///
    /// 責務: トークン列全体が許可済み構文だけで完結することを確認します。
    mutating func parse() throws -> OBDPIDFormulaValue {
        let value = try parseBitwiseOr(depth: 1)
        guard index == tokens.count else { throw OBDPIDFormulaError.invalidExpression }
        return value
    }

    /// ビットOR演算（`|`）を左結合で解析します。
    ///
    /// 責務: 最弱優先順位の `|` を左結合で評価します。
    private mutating func parseBitwiseOr(depth: Int) throws -> OBDPIDFormulaValue {
        var value = try parseBitwiseAnd(depth: depth)
        while let op = consumeOne(of: [.bitwiseOr]) {
            let right = try parseBitwiseAnd(depth: depth)
            value = try OBDPIDFormulaBitwiseSupport.evaluateBitwise(operation: op, lhs: value, rhs: right)
        }
        return value
    }

    /// ビットAND演算（`&`）を左結合で解析します。
    ///
    /// 責務: `&` 演算子を左結合で評価します。
    private mutating func parseBitwiseAnd(depth: Int) throws -> OBDPIDFormulaValue {
        var value = try parseShift(depth: depth)
        while let op = consumeOne(of: [.bitwiseAnd]) {
            let right = try parseShift(depth: depth)
            value = try OBDPIDFormulaBitwiseSupport.evaluateBitwise(operation: op, lhs: value, rhs: right)
        }
        return value
    }

    /// シフト演算（`<<`, `>>`）を左結合で解析します。
    ///
    /// 責務: ビットシフト演算子を左結合で評価します。
    private mutating func parseShift(depth: Int) throws -> OBDPIDFormulaValue {
        var value = try parseAdditive(depth: depth)
        while let op = consumeOne(of: [.shiftLeft, .shiftRight]) {
            let right = try parseAdditive(depth: depth)
            value = try OBDPIDFormulaBitwiseSupport.evaluateShift(operation: op, lhs: value, rhs: right)
        }
        return value
    }

    /// 加減算（`+`, `-`）を左結合で解析します。
    ///
    /// 責務: 加算と減算を左結合で評価します。
    private mutating func parseAdditive(depth: Int) throws -> OBDPIDFormulaValue {
        var value = try parseMultiplicative(depth: depth)
        while let op = consumeOne(of: [.plus, .minus]) {
            let right = try parseMultiplicative(depth: depth)
            value = try OBDPIDFormulaBitwiseSupport.evaluateArithmetic(operation: op, lhs: value, rhs: right)
        }
        return value
    }

    /// 乗除算（`*`, `/`）を左結合で解析します。
    ///
    /// 責務: 乗算と除算を左結合で評価します。
    private mutating func parseMultiplicative(depth: Int) throws -> OBDPIDFormulaValue {
        var value = try parseUnary(depth: depth)
        while let op = consumeOne(of: [.multiply, .divide]) {
            let right = try parseUnary(depth: depth)
            value = try OBDPIDFormulaBitwiseSupport.evaluateArithmetic(operation: op, lhs: value, rhs: right)
        }
        return value
    }

    /// 単項符号（`+`, `-`）を解析します。
    ///
    /// 責務: 再帰深度上限を検査しつつ先頭の正負符号を適用します。
    private mutating func parseUnary(depth: Int) throws -> OBDPIDFormulaValue {
        try guardDepth(depth)
        if consume(.plus) {
            return try parseUnary(depth: depth + 1)
        }
        if consume(.minus) {
            let operand = try parseUnary(depth: depth + 1)
            if operand.isPlaceholder {
                return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
            }
            return OBDPIDFormulaValue(value: -operand.value, isConstant: operand.isConstant)
        }
        return try parsePrimary(depth: depth)
    }

    /// 数値、バイト変数、関数呼出、または括弧式を解析します。
    ///
    /// 責務: 最小式要素を解決し、括弧や関数呼出ごとに再帰深度を検証します。
    private mutating func parsePrimary(depth: Int) throws -> OBDPIDFormulaValue {
        try guardDepth(depth)
        guard index < tokens.count else { throw OBDPIDFormulaError.invalidExpression }
        let token = tokens[index]
        switch token {
        case .leftParen:
            index += 1
            let inner = try parseBitwiseOr(depth: depth + 1)
            guard consume(.rightParen) else { throw OBDPIDFormulaError.invalidExpression }
            return inner
        case .number(let number):
            index += 1
            return OBDPIDFormulaValue(value: number, isConstant: true)
        case .variable(let name, let varIndex):
            index += 1
            return try resolveVariable(name: name, byteIndex: varIndex)
        case .function(let fn):
            index += 1
            return try parseFunctionCall(fn, depth: depth + 1)
        default:
            throw OBDPIDFormulaError.invalidExpression
        }
    }

    /// 関数呼出 `fn(arg1, ...)` を解析します。
    ///
    /// 責務: 関数名の直後に `(` があることを必須とし、引数一覧を評価して関数本体へ渡します。
    private mutating func parseFunctionCall(
        _ function: OBDPIDFormulaFunction,
        depth: Int
    ) throws -> OBDPIDFormulaValue {
        try guardDepth(depth)
        guard consume(.leftParen) else { throw OBDPIDFormulaError.invalidExpression }
        var arguments: [OBDPIDFormulaValue] = []
        if !consume(.rightParen) {
            while true {
                arguments.append(try parseBitwiseOr(depth: depth))
                if consume(.comma) {
                    continue
                }
                guard consume(.rightParen) else { throw OBDPIDFormulaError.invalidExpression }
                break
            }
        }
        return try OBDPIDFormulaBitwiseSupport.evaluateFunction(function, arguments: arguments)
    }

    /// バイト変数参照を現在の評価/検証モードに従って解決します。
    ///
    /// 責務: バイト位置不足時は `.unavailableVariable` を送出し、評価値または静的プレースホルダを返します。
    private func resolveVariable(name: Character, byteIndex: Int) throws -> OBDPIDFormulaValue {
        switch mode {
        case .evaluate(let bytes):
            guard byteIndex < bytes.count else {
                throw OBDPIDFormulaError.unavailableVariable(name)
            }
            return OBDPIDFormulaValue(value: Double(bytes[byteIndex]), isConstant: false)
        case .validate(let requiredByteCount):
            guard byteIndex < requiredByteCount else {
                throw OBDPIDFormulaError.unavailableVariable(name)
            }
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
    }

    /// 再帰深度がDoS上限を超えていないか検査します。
    ///
    /// 責務: 16段を超えるネストを `.invalidExpression` で拒否します。
    private func guardDepth(_ depth: Int) throws {
        guard depth <= OBDPIDFormulaEvaluator.maxRecursionDepth else {
            throw OBDPIDFormulaError.invalidExpression
        }
    }

    /// 現在トークンが候補集合に含まれていれば消費して返します。
    ///
    /// 責務: 対象演算子トークンを現在位置で1つ消費します。
    private mutating func consumeOne(of candidates: [OBDPIDFormulaToken]) -> OBDPIDFormulaToken? {
        guard index < tokens.count, candidates.contains(tokens[index]) else { return nil }
        defer { index += 1 }
        return tokens[index]
    }

    /// 現在トークンが期待トークンに一致すれば消費します。
    ///
    /// 責務: 括弧やカンマなどの区切りトークンを照合し位置を進めます。
    private mutating func consume(_ expected: OBDPIDFormulaToken) -> Bool {
        guard index < tokens.count, tokens[index] == expected else { return false }
        index += 1
        return true
    }
}
