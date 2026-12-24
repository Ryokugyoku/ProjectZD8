import Foundation

/// PID数式内で許可されるビット・符号付き変換関数です。
nonisolated enum OBDPIDFormulaFunction: String, CaseIterable, Sendable {
    /// 1バイト符号付き整数（-128...127）へ変換します。
    case s8
    /// 2バイトビッグエンディアン符号なし整数へ変換します。
    case u16
    /// 2バイトビッグエンディアン符号付き整数へ変換します。
    case s16
    /// 4バイトビッグエンディアン符号なし整数へ変換します。
    case u32
    /// 4バイトビッグエンディアン符号付き整数へ変換します。
    case s32
    /// 2バイトリトルエンディアン符号なし整数へ変換します。
    case u16le
    /// 2バイトリトルエンディアン符号付き整数へ変換します。
    case s16le
    /// 指定ビット位置（0...7）の0/1を抽出します。
    case bit
    /// 指定ビット範囲（`msb >= lsb`, 0...7）を右詰め整数として抽出します。
    case bits

    /// 関数が期待する引数の個数です。
    var argumentCount: Int {
        switch self {
        case .s8: 1
        case .u16, .s16, .u16le, .s16le, .bit: 2
        case .bits: 3
        case .u32, .s32: 4
        }
    }
}

/// PID数式評価および静的検証で受け渡す中間値です。
nonisolated struct OBDPIDFormulaValue: Equatable, Sendable {
    /// 評価値です。静的検証時のプレースホルダでは `0` を保持します。
    let value: Double
    /// 定数式のみで構成された値かどうかです。
    let isConstant: Bool
    /// 静的検証中に変数へ依存するため実値が未確定であることを示します。
    let isPlaceholder: Bool

    /// 確定数値またはプレースホルダから中間値を生成します。
    ///
    /// 責務: 評価済み数値と定数フラグ・未確定フラグを組み合わせて保持します。
    init(value: Double, isConstant: Bool, isPlaceholder: Bool = false) {
        self.value = value
        self.isConstant = isConstant
        self.isPlaceholder = isPlaceholder
    }
}

/// PID数式の四則・ビット演算および2の補数関数評価を提供します。
nonisolated enum OBDPIDFormulaBitwiseSupport {
    /// 四則二項演算を実行します。
    ///
    /// 責務: `+`, `-`, `*`, `/` を実行し、定数および実行時のゼロ除算・非有限値を検査します。
    static func evaluateArithmetic(
        operation: OBDPIDFormulaToken,
        lhs: OBDPIDFormulaValue,
        rhs: OBDPIDFormulaValue
    ) throws -> OBDPIDFormulaValue {
        if operation == .divide, !rhs.isPlaceholder, rhs.value == 0 {
            throw OBDPIDFormulaError.divisionByZero
        }
        if lhs.isPlaceholder || rhs.isPlaceholder {
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
        let result = try applyBinaryArithmetic(operation: operation, lhs: lhs.value, rhs: rhs.value)
        guard result.isFinite else { throw OBDPIDFormulaError.nonFiniteResult }
        return OBDPIDFormulaValue(value: result, isConstant: lhs.isConstant && rhs.isConstant)
    }

    /// 確定数値同士の四則演算を適用します。
    ///
    /// 責務: 演算子トークンに応じた実数演算結果を返します。
    private static func applyBinaryArithmetic(
        operation: OBDPIDFormulaToken,
        lhs: Double,
        rhs: Double
    ) throws -> Double {
        switch operation {
        case .plus: lhs + rhs
        case .minus: lhs - rhs
        case .multiply: lhs * rhs
        case .divide: lhs / rhs
        default: throw OBDPIDFormulaError.invalidExpression
        }
    }

    /// ビットAND / OR 演算を実行します。
    ///
    /// 責務: 被演算子が `0...UInt32.max` の整数であることを検証してビット演算結果を返します。
    static func evaluateBitwise(
        operation: OBDPIDFormulaToken,
        lhs: OBDPIDFormulaValue,
        rhs: OBDPIDFormulaValue
    ) throws -> OBDPIDFormulaValue {
        let left = try requireUInt32(lhs)
        let right = try requireUInt32(rhs)
        guard let left, let right else {
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
        let raw = operation == .bitwiseAnd ? (left & right) : (left | right)
        return OBDPIDFormulaValue(value: Double(raw), isConstant: lhs.isConstant && rhs.isConstant)
    }

    /// ビットシフト演算（`<<` / `>>`）を実行します。
    ///
    /// 責務: シフト量が定数整数 `0...31` かつ左辺が `0...UInt32.max` 整数であることを検証してシフト結果を返します。
    static func evaluateShift(
        operation: OBDPIDFormulaToken,
        lhs: OBDPIDFormulaValue,
        rhs: OBDPIDFormulaValue
    ) throws -> OBDPIDFormulaValue {
        let shift = try requireConstantInt(rhs, in: 0...31)
        guard let left = try requireUInt32(lhs) else {
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
        let shifted: UInt32 = operation == .shiftLeft
            ? UInt32(truncatingIfNeeded: UInt64(left) << shift)
            : (left >> shift)
        return OBDPIDFormulaValue(value: Double(shifted), isConstant: lhs.isConstant && rhs.isConstant)
    }

    /// 許可リスト済み関数を評価します。
    ///
    /// 責務: 引数個数・定数位置引数・バイト範囲を検証し、符号変換やビット抽出結果を返します。
    static func evaluateFunction(
        _ function: OBDPIDFormulaFunction,
        arguments: [OBDPIDFormulaValue]
    ) throws -> OBDPIDFormulaValue {
        guard arguments.count == function.argumentCount else {
            throw OBDPIDFormulaError.invalidExpression
        }
        switch function {
        case .bit:
            return try evaluateBitFunction(value: arguments[0], position: arguments[1])
        case .bits:
            return try evaluateBitsFunction(value: arguments[0], msb: arguments[1], lsb: arguments[2])
        default:
            return try evaluateIntegerConversion(function, arguments: arguments)
        }
    }

    /// `bit(X, pos)` を評価します。
    ///
    /// 責務: `pos` が定数整数 `0...7` であることを検証し、該当ビット（0または1）を返します。
    private static func evaluateBitFunction(
        value: OBDPIDFormulaValue,
        position: OBDPIDFormulaValue
    ) throws -> OBDPIDFormulaValue {
        let bitPos = try requireConstantInt(position, in: 0...7)
        guard let integer = try requireUInt32(value) else {
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
        return OBDPIDFormulaValue(value: Double((integer >> bitPos) & 1), isConstant: value.isConstant)
    }

    /// `bits(X, msb, lsb)` を評価します。
    ///
    /// 責務: `7 >= msb >= lsb >= 0` の定数整数範囲を検証し、抽出ビット列を返します。
    private static func evaluateBitsFunction(
        value: OBDPIDFormulaValue,
        msb: OBDPIDFormulaValue,
        lsb: OBDPIDFormulaValue
    ) throws -> OBDPIDFormulaValue {
        let high = try requireConstantInt(msb, in: 0...7)
        let low = try requireConstantInt(lsb, in: 0...high)
        guard let integer = try requireUInt32(value) else {
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
        let width = high - low + 1
        let mask: UInt32 = (1 << width) - 1
        return OBDPIDFormulaValue(value: Double((integer >> low) & mask), isConstant: value.isConstant)
    }

    /// `s8`/`u16`/`s16`/`u16le`/`s16le`/`u32`/`s32` のバイト結合と2の補数変換を実行します。
    ///
    /// 責務: 全バイト引数が `0...255` の整数であることを検証し、エンディアンおよび符号付き変換結果を返します。
    private static func evaluateIntegerConversion(
        _ function: OBDPIDFormulaFunction,
        arguments: [OBDPIDFormulaValue]
    ) throws -> OBDPIDFormulaValue {
        let bytes = try arguments.map { try requireByte($0) }
        if bytes.contains(where: { $0 == nil }) {
            return OBDPIDFormulaValue(value: 0, isConstant: false, isPlaceholder: true)
        }
        let resolved = bytes.compactMap { $0 }
        let isConstant = arguments.allSatisfy(\.isConstant)
        return OBDPIDFormulaValue(value: combineBytes(function, bytes: resolved), isConstant: isConstant)
    }

    /// 検証済みバイト配列を指定関数の整数値へ変換します。
    ///
    /// 責務: ビッグ/リトルエンディアン結合および2の補数符号拡張を純粋計算として適用します。
    private static func combineBytes(_ function: OBDPIDFormulaFunction, bytes: [UInt8]) -> Double {
        switch function {
        case .s8:
            return Double(Int8(bitPattern: bytes[0]))
        case .u16:
            return Double((UInt16(bytes[0]) << 8) | UInt16(bytes[1]))
        case .s16:
            let raw = (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
            return Double(Int16(bitPattern: raw))
        case .u16le:
            return Double((UInt16(bytes[1]) << 8) | UInt16(bytes[0]))
        case .s16le:
            let raw = (UInt16(bytes[1]) << 8) | UInt16(bytes[0])
            return Double(Int16(bitPattern: raw))
        case .u32:
            let raw = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
            return Double(raw)
        case .s32:
            let raw = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
            return Double(Int32(bitPattern: raw))
        case .bit, .bits:
            return 0
        }
    }

    /// 値が有限かつ `0...UInt32.max` の整数であることを検証します。
    ///
    /// 責務: ビット演算用の符号なし32bit整数ドメインを強制します。
    static func requireUInt32(_ value: OBDPIDFormulaValue) throws -> UInt32? {
        if value.isPlaceholder { return nil }
        guard value.value.isFinite else { throw OBDPIDFormulaError.nonFiniteResult }
        guard value.value >= 0,
              value.value <= Double(UInt32.max),
              value.value.rounded(.towardZero) == value.value else {
            throw OBDPIDFormulaError.invalidExpression
        }
        return UInt32(value.value)
    }

    /// 値が有限かつ `0...255` の整数であることを検証します。
    ///
    /// 責務: マルチバイト結合関数の各バイト引数が1バイト範囲内であることを保証します。
    private static func requireByte(_ value: OBDPIDFormulaValue) throws -> UInt8? {
        if value.isPlaceholder { return nil }
        guard value.value.isFinite else { throw OBDPIDFormulaError.nonFiniteResult }
        guard value.value >= 0,
              value.value <= 255,
              value.value.rounded(.towardZero) == value.value else {
            throw OBDPIDFormulaError.invalidExpression
        }
        return UInt8(value.value)
    }

    /// 値が定数整数であり指定範囲に収まることを検証します。
    ///
    /// 責務: シフト量やビット位置引数がリテラル/定数整数で許可範囲内であることを強制します。
    private static func requireConstantInt(
        _ value: OBDPIDFormulaValue,
        in range: ClosedRange<Int>
    ) throws -> Int {
        guard value.isConstant, !value.isPlaceholder else {
            throw OBDPIDFormulaError.invalidExpression
        }
        guard value.value.isFinite else { throw OBDPIDFormulaError.nonFiniteResult }
        guard value.value >= Double(range.lowerBound),
              value.value <= Double(range.upperBound),
              value.value.rounded(.towardZero) == value.value else {
            throw OBDPIDFormulaError.invalidExpression
        }
        return Int(value.value)
    }
}
