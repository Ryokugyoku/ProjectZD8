/// SAE J2012 規格に基づき OBD-II 故障コード（2 バイト）のデコードと標準汎用領域判定を行うポリシーです。
nonisolated public struct DiagnosticTroubleCodeDecoderPolicy: Sendable {
    /// デコードポリシーを生成します。
    ///
    /// 責務: ステートレスな SAE J2012 デコードおよび領域判定ポリシーを生成します。
    public init() {}

    /// 2 バイトの OBD-II 応答データを SAE J2012 故障コード値型へデコードします。
    ///
    /// 責務: `0x0000` パディングを除外し、系統・5 文字コード・標準汎用判定を付与した `DiagnosticTroubleCode` を返します。
    /// - Parameters:
    ///   - highByte: DTC 第 1 バイト（上位バイト）。
    ///   - lowByte: DTC 第 2 バイト（下位バイト）。
    ///   - kind: 取得元サービス種別（03 / 07 / 0A）。
    ///   - ecuCanID: `ATH1` 有効時に識別された送信元 ECU CAN ID（不明時は `nil`）。
    /// - Returns: デコードされた故障コード。`0x0000` の場合は `nil`。
    public func decode(
        highByte: UInt8,
        lowByte: UInt8,
        kind: DiagnosticTroubleCodeKind,
        ecuCanID: UInt32? = nil
    ) -> DiagnosticTroubleCode? {
        Self.decode(highByte: highByte, lowByte: lowByte, kind: kind, ecuCanID: ecuCanID)
    }

    /// 2 バイトの OBD-II 応答データを SAE J2012 故障コード値型へデコードします。
    ///
    /// 責務: `0x0000` パディングを除外し、系統・5 文字コード・標準汎用判定を付与した `DiagnosticTroubleCode` を返します。
    /// - Parameters:
    ///   - highByte: DTC 第 1 バイト（上位バイト）。
    ///   - lowByte: DTC 第 2 バイト（下位バイト）。
    ///   - kind: 取得元サービス種別（03 / 07 / 0A）。
    ///   - ecuCanID: `ATH1` 有効時に識別された送信元 ECU CAN ID（不明時は `nil`）。
    /// - Returns: デコードされた故障コード。`0x0000` の場合は `nil`。
    public static func decode(
        highByte: UInt8,
        lowByte: UInt8,
        kind: DiagnosticTroubleCodeKind,
        ecuCanID: UInt32? = nil
    ) -> DiagnosticTroubleCode? {
        guard highByte != 0 || lowByte != 0 else { return nil }
        guard let system = DiagnosticTroubleCodeSystem(categoryBits: (highByte >> 6) & 0x03) else {
            return nil
        }
        let secondDigit = (highByte >> 4) & 0x03
        let thirdNibble = highByte & 0x0F
        let fourthNibble = (lowByte >> 4) & 0x0F
        let fifthNibble = lowByte & 0x0F
        let code = formatCode(
            system: system,
            secondDigit: secondDigit,
            thirdNibble: thirdNibble,
            fourthNibble: fourthNibble,
            fifthNibble: fifthNibble
        )
        let isStandard = isStandardSAEJ2012(
            system: system,
            secondDigit: secondDigit,
            thirdNibble: thirdNibble
        )
        return DiagnosticTroubleCode(
            code: code,
            kind: kind,
            system: system,
            isStandardSAEJ2012: isStandard,
            rawBytes: [highByte, lowByte],
            ecuCanID: ecuCanID
        )
    }

    /// 2 バイト配列から SAE J2012 故障コード値型へデコードします。
    ///
    /// 責務: バイト長が 2 であることを検証した上で `decode(highByte:lowByte:kind:ecuCanID:)` へ委譲します。
    /// - Parameters:
    ///   - rawBytes: 2 バイトの DTC 生バイト配列。
    ///   - kind: 取得元サービス種別。
    ///   - ecuCanID: 送信元 ECU CAN ID（不明時は `nil`）。
    /// - Returns: デコードされた故障コード。長さ不正または `0x0000` の場合は `nil`。
    public static func decode(
        rawBytes: [UInt8],
        kind: DiagnosticTroubleCodeKind,
        ecuCanID: UInt32? = nil
    ) -> DiagnosticTroubleCode? {
        guard rawBytes.count == 2 else { return nil }
        return decode(highByte: rawBytes[0], lowByte: rawBytes[1], kind: kind, ecuCanID: ecuCanID)
    }

    /// Service `02 02 00` 等の 2 バイト表現から 5 文字コード文字列のみをデコードします。
    ///
    /// 責務: サービス種別を伴わないトリガー DTC バイト列から `0x0000` を除外して 5 文字コード文字列を生成します。
    /// - Parameters:
    ///   - highByte: DTC 第 1 バイト。
    ///   - lowByte: DTC 第 2 バイト。
    /// - Returns: 5 文字の SAE J2012 コード文字列。`0x0000` の場合は `nil`。
    public func decodeCodeString(highByte: UInt8, lowByte: UInt8) -> String? {
        Self.decodeCodeString(highByte: highByte, lowByte: lowByte)
    }

    /// Service `02 02 00` 等の 2 バイト表現から 5 文字コード文字列のみをデコードします。
    ///
    /// 責務: サービス種別を伴わないトリガー DTC バイト列から `0x0000` を除外して 5 文字コード文字列を生成します。
    /// - Parameters:
    ///   - highByte: DTC 第 1 バイト。
    ///   - lowByte: DTC 第 2 バイト。
    /// - Returns: 5 文字の SAE J2012 コード文字列。`0x0000` の場合は `nil`。
    public static func decodeCodeString(highByte: UInt8, lowByte: UInt8) -> String? {
        guard highByte != 0 || lowByte != 0 else { return nil }
        guard let system = DiagnosticTroubleCodeSystem(categoryBits: (highByte >> 6) & 0x03) else {
            return nil
        }
        return formatCode(
            system: system,
            secondDigit: (highByte >> 4) & 0x03,
            thirdNibble: highByte & 0x0F,
            fourthNibble: (lowByte >> 4) & 0x0F,
            fifthNibble: lowByte & 0x0F
        )
    }

    /// 5 文字故障コード文字列が ISO/SAE 汎用標準領域に属するかを厳格判定します。
    ///
    /// 責務: `P0`/`C0`/`B0`/`U0`/`P2`/`P34`〜`P39` のみ標準汎用と判定し、メーカー固有・予約領域や不正形式は `false` を返します。
    /// - Parameter code: 判定対象の 5 文字故障コード文字列。
    /// - Returns: ISO/SAE 標準汎用領域に属する場合は `true`。
    public func isStandardSAEJ2012(code: String) -> Bool {
        Self.isStandardSAEJ2012(code: code)
    }

    /// 5 文字故障コード文字列が ISO/SAE 汎用標準領域に属するかを厳格判定します。
    ///
    /// 責務: `P0`/`C0`/`B0`/`U0`/`P2`/`P34`〜`P39` のみ標準汎用と判定し、メーカー固有・予約領域や不正形式は `false` を返します。
    /// - Parameter code: 判定対象の 5 文字故障コード文字列。
    /// - Returns: ISO/SAE 標準汎用領域に属する場合は `true`。
    public static func isStandardSAEJ2012(code: String) -> Bool {
        let normalized = code.uppercased()
        guard normalized != "P0000" else { return false }
        let scalars = Array(normalized.unicodeScalars)
        guard scalars.count == 5,
              let system = DiagnosticTroubleCodeSystem(rawValue: String(scalars[0])),
              let secondDigit = parseHexNibble(scalars[1]),
              secondDigit <= 3,
              let thirdNibble = parseHexNibble(scalars[2]),
              parseHexNibble(scalars[3]) != nil,
              parseHexNibble(scalars[4]) != nil else {
            return false
        }
        return isStandardSAEJ2012(system: system, secondDigit: secondDigit, thirdNibble: thirdNibble)
    }

    /// 故障コード文字列の先頭文字から系統区分（P/C/B/U）を抽出します。
    ///
    /// 責務: コード先頭文字を大文字化して対応する `DiagnosticTroubleCodeSystem` へ写像します。
    /// - Parameter code: 故障コード文字列。
    /// - Returns: 先頭文字に対応する系統区分。該当なしの場合は `nil`。
    public static func system(of code: String) -> DiagnosticTroubleCodeSystem? {
        guard let first = code.first else { return nil }
        return DiagnosticTroubleCodeSystem(rawValue: String(first).uppercased())
    }

    /// SAE J2012 一次規格境界に基づき標準汎用コードかどうかを判定します。
    ///
    /// 責務: 第 2 桁 `0`（`P0`/`C0`/`B0`/`U0`）、`P2xxx`、`P34xx`〜`P39xx` のみを標準として許可します。
    private static func isStandardSAEJ2012(
        system: DiagnosticTroubleCodeSystem,
        secondDigit: UInt8,
        thirdNibble: UInt8
    ) -> Bool {
        if secondDigit == 0 {
            return true
        }
        guard system == .powertrain else {
            return false
        }
        if secondDigit == 2 {
            return true
        }
        return secondDigit == 3 && (4...9).contains(thirdNibble)
    }

    /// 各桁の値から 5 文字の SAE J2012 コード文字列を組み立てます。
    ///
    /// 責務: 系統接頭辞と 4 桁のニブル値を大文字 16 進 5 文字表記へ連結します。
    private static func formatCode(
        system: DiagnosticTroubleCodeSystem,
        secondDigit: UInt8,
        thirdNibble: UInt8,
        fourthNibble: UInt8,
        fifthNibble: UInt8
    ) -> String {
        let digit2 = String(secondDigit)
        let digit3 = hexDigit(thirdNibble)
        let digit4 = hexDigit(fourthNibble)
        let digit5 = hexDigit(fifthNibble)
        return "\(system.codePrefix)\(digit2)\(digit3)\(digit4)\(digit5)"
    }

    /// 0〜15 の値を大文字 16 進 1 文字へ変換します。
    ///
    /// 責務: 下位 4 ビット値を `0`〜`9` または `A`〜`F` の文字へ写像します。
    private static func hexDigit(_ nibble: UInt8) -> String {
        String(nibble & 0x0F, radix: 16, uppercase: true)
    }

    /// ASCII 16 進文字スカラーを 0〜15 の数値へ変換します。
    ///
    /// 責務: `0`〜`9` および `A`〜`F` をニブル値へ変換し、範囲外は `nil` を返します。
    private static func parseHexNibble(_ scalar: UnicodeScalar) -> UInt8? {
        switch scalar.value {
        case 48...57: return UInt8(scalar.value - 48)
        case 65...70: return UInt8(scalar.value - 55)
        default: return nil
        }
    }
}
