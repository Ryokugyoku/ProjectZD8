import Foundation

/// PID数式の字句要素です。
nonisolated enum OBDPIDFormulaToken: Equatable, Sendable {
    /// 数値リテラルです。
    case number(Double)
    /// バイト変数（`A`...`H`）と0始まりバイト位置です。
    case variable(Character, Int)
    /// 許可リスト済み関数名です。
    case function(OBDPIDFormulaFunction)
    /// `+` 演算子です。
    case plus
    /// `-` 演算子です。
    case minus
    /// `*` 演算子です。
    case multiply
    /// `/` 演算子です。
    case divide
    /// `&` 演算子です。
    case bitwiseAnd
    /// `|` 演算子です。
    case bitwiseOr
    /// `<<` 演算子です。
    case shiftLeft
    /// `>>` 演算子です。
    case shiftRight
    /// `(` です。
    case leftParen
    /// `)` です。
    case rightParen
    /// `,` です。
    case comma
}

/// PID数式文字列をDoS上限・許可文字/識別子完全一致の規則でトークン列へ変換します。
nonisolated enum OBDPIDFormulaTokenizer {
    /// 数式文字列を上限検証付きでトークン列へ変換します。
    ///
    /// 責務: 式長・トークン数上限・許可文字/識別子完全一致を検証してトークン列を生成します。
    /// - Parameters:
    ///   - expression: 解析対象の数式文字列。
    ///   - maxLength: 許容最大文字数。
    ///   - maxTokens: 許容最大トークン数。
    /// - Returns: トークン列。
    /// - Throws: 上限超過または未許可文字・識別子を含む場合は `OBDPIDFormulaError.invalidExpression`。
    static func tokenize(
        _ expression: String,
        maxLength: Int,
        maxTokens: Int
    ) throws -> [OBDPIDFormulaToken] {
        guard expression.count <= maxLength else {
            throw OBDPIDFormulaError.invalidExpression
        }
        let characters = Array(expression)
        var index = 0
        var tokens: [OBDPIDFormulaToken] = []

        while index < characters.count {
            if characters[index].isWhitespace {
                index += 1
                continue
            }
            guard tokens.count < maxTokens else {
                throw OBDPIDFormulaError.invalidExpression
            }
            tokens.append(try scanNextToken(characters: characters, index: &index))
        }
        guard !tokens.isEmpty else {
            throw OBDPIDFormulaError.invalidExpression
        }
        return tokens
    }

    /// 1トークン分を現在位置から切り出して位置を進めます。
    ///
    /// 責務: 数値、識別子（変数・許可関数）、および許可済み1〜2文字演算子を判定します。
    private static func scanNextToken(
        characters: [Character],
        index: inout Int
    ) throws -> OBDPIDFormulaToken {
        let current = characters[index]
        if let operatorToken = scanOperator(characters: characters, index: &index) {
            return operatorToken
        }
        if isASCIIDigit(current) || current == "." {
            return try scanNumber(characters: characters, index: &index)
        }
        if isIdentifierStart(current) {
            return try scanIdentifier(characters: characters, index: &index)
        }
        throw OBDPIDFormulaError.invalidExpression
    }

    /// 1〜2文字の許可演算子・区切り記号を走査します。
    ///
    /// 責務: `<<`/`>>` の2文字演算子を優先し、許可記号のみをトークン化します。
    private static func scanOperator(
        characters: [Character],
        index: inout Int
    ) -> OBDPIDFormulaToken? {
        let current = characters[index]
        let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
        if current == "<", next == "<" {
            index += 2
            return .shiftLeft
        }
        if current == ">", next == ">" {
            index += 2
            return .shiftRight
        }
        guard let token = singleCharacterToken(current) else {
            return nil
        }
        index += 1
        return token
    }

    /// 1文字の許可演算子または括弧・カンマを対応トークンへ変換します。
    ///
    /// 責務: 単一記号を対応する `OBDPIDFormulaToken` へ写像します。
    private static func singleCharacterToken(_ character: Character) -> OBDPIDFormulaToken? {
        switch character {
        case "+": .plus
        case "-": .minus
        case "*": .multiply
        case "/": .divide
        case "&": .bitwiseAnd
        case "|": .bitwiseOr
        case "(": .leftParen
        case ")": .rightParen
        case ",": .comma
        default: nil
        }
    }

    /// 10進整数、小数、または科学技術表記（`e`/`E`）リテラルを走査します。
    ///
    /// 責務: 仮数部と任意指数部を切り出し、有限 `Double` トークンを生成します。
    private static func scanNumber(
        characters: [Character],
        index: inout Int
    ) throws -> OBDPIDFormulaToken {
        let start = index
        consumeMantissa(characters: characters, index: &index)
        try consumeExponentIfPresent(characters: characters, index: &index)
        let slice = String(characters[start..<index])
        guard let value = Double(slice), value.isFinite else {
            throw OBDPIDFormulaError.invalidExpression
        }
        return .number(value)
    }

    /// 数値リテラルの仮数部（数字列と高々1個の小数点）を消費します。
    ///
    /// 責務: `e`/`E` または非数値文字の手前まで仮数部を進めて位置を更新します。
    private static func consumeMantissa(
        characters: [Character],
        index: inout Int
    ) {
        var dotCount = 0
        while index < characters.count {
            let ch = characters[index]
            if ch == "." {
                dotCount += 1
                if dotCount > 1 { break }
                index += 1
            } else if isASCIIDigit(ch) {
                index += 1
            } else {
                break
            }
        }
    }

    /// `e`/`E` に続く指数部（任意符号と1桁以上のASCII数字）を消費します。
    ///
    /// 責務: 指数表記が開始された場合に指数桁欠落（`1e`, `1e+` 等）を拒否します。
    private static func consumeExponentIfPresent(
        characters: [Character],
        index: inout Int
    ) throws {
        guard index < characters.count,
              characters[index] == "e" || characters[index] == "E" else {
            return
        }
        index += 1
        if index < characters.count,
           characters[index] == "+" || characters[index] == "-" {
            index += 1
        }
        let digitsStart = index
        while index < characters.count, isASCIIDigit(characters[index]) {
            index += 1
        }
        guard index > digitsStart else {
            throw OBDPIDFormulaError.invalidExpression
        }
    }

    /// 識別子トークン全体を読み取り、変数または許可関数へ分類します。
    ///
    /// 責務: 識別子全体が `A`...`H` または許可関数集合と完全一致することを確認します。
    private static func scanIdentifier(
        characters: [Character],
        index: inout Int
    ) throws -> OBDPIDFormulaToken {
        let start = index
        while index < characters.count, isIdentifierBody(characters[index]) {
            index += 1
        }
        let name = String(characters[start..<index])
        if name.count == 1, let ch = name.first, let varIndex = byteVariableIndex(for: ch) {
            return .variable(ch, varIndex)
        }
        if let function = OBDPIDFormulaFunction(rawValue: name) {
            return .function(function)
        }
        throw OBDPIDFormulaError.invalidExpression
    }

    /// 許可済みバイト変数文字（`A`...`H`）を0始まり位置へ変換します。
    ///
    /// 責務: ASCII `'A'...'H'` を `0...7` のインデックスへ写像します。
    private static func byteVariableIndex(for character: Character) -> Int? {
        guard let ascii = character.asciiValue,
              ascii >= 0x41, ascii < 0x41 + 8 else {
            return nil
        }
        return Int(ascii - 0x41)
    }

    /// ASCII 10進数字（`0`...`9`）か判定します。
    ///
    /// 責務: 非ASCII数字文字を除外して厳密な10進数字判定を行います。
    private static func isASCIIDigit(_ character: Character) -> Bool {
        guard let ascii = character.asciiValue else { return false }
        return ascii >= 0x30 && ascii <= 0x39
    }

    /// ASCII識別子の先頭文字か判定します。
    ///
    /// 責務: 英字または `_` のみを識別子先頭として許可します。
    private static func isIdentifierStart(_ character: Character) -> Bool {
        guard let ascii = character.asciiValue else { return false }
        return (ascii >= 0x41 && ascii <= 0x5A)
            || (ascii >= 0x61 && ascii <= 0x7A)
            || ascii == 0x5F
    }

    /// ASCII識別子の後続文字か判定します。
    ///
    /// 責務: 英数字または `_` のみを識別子の一部として許可します。
    private static func isIdentifierBody(_ character: Character) -> Bool {
        isIdentifierStart(character) || isASCIIDigit(character)
    }
}
