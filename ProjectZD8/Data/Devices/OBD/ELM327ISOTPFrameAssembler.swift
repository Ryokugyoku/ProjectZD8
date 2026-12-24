import Foundation

/// `ATH0`/`ATH1` の単一フレームおよび ISO-TP マルチフレーム応答からUDSペイロード列を再構成します。
nonisolated struct ELM327ISOTPFrameAssembler: Sendable {
    /// 再構成された単一UDSメッセージです。
    struct Message: Equatable, Sendable {
        /// `ATH1` 時に抽出されたCAN IDです。`ATH0` の場合は `nil` です。
        let canID: UInt32?
        /// CAN ID・PCI・パディングを除去したUDSペイロードバイト列です。
        let payload: [UInt8]
    }

    /// ELM応答文字列のフレーム再構成結果です。
    struct AssemblyResult: Equatable, Sendable {
        /// 再構成に成功したUDSメッセージ列です（出現順）。
        let messages: [Message]
        /// `NO DATA` 行が含まれていたかどうかです。
        let sawNoData: Bool
        /// アダプター拒否またはバスエラー行が含まれていたかどうかです。
        let sawRejection: Bool
        /// 解釈不能な行やISO-TP連番・データ長不整合があったかどうかです。
        let hasMalformedFrame: Bool
    }

    /// `ATH0` マルチフレームの進行中バッファです。
    private struct ATH0MultiFrameBuffer {
        /// 総長行で宣言された総バイト数です。
        let expectedLength: Int
        /// 次に期待するフレーム番号（`0...15`）です。
        var expectedIndex = 0
        /// これまでに収集したバイト列です。
        var bytes: [UInt8] = []
    }

    /// `ATH1` マルチフレームの進行中バッファです。
    private struct ATH1MultiFrameBuffer {
        /// First Frameで宣言された12bit総バイト数です。
        let expectedLength: Int
        /// 次に期待するConsecutive Frame番号（`0...15`）です。
        var expectedSequence = 1
        /// これまでに収集したバイト列です。
        var bytes: [UInt8] = []
    }

    /// 1回の応答文字列解析で共有する作業状態です。
    private struct AssemblyState {
        var messages: [Message] = []
        var sawNoData = false
        var sawRejection = false
        var hasMalformedFrame = false
        var ath0Buffer: ATH0MultiFrameBuffer?
        var ath1Buffers: [UInt32: ATH1MultiFrameBuffer] = [:]
    }

    /// アダプター拒否またはバス異常を示すキーワード一覧です。
    private static let rejectionKeywords = [
        "?",
        "UNABLE TO CONNECT",
        "UNABLE",
        "BUS ERROR",
        "CAN ERROR",
        "STOPPED",
        "BUFFER FULL",
        "OUT OF MEMORY",
        "DATA ERROR",
        "ERROR"
    ]

    /// 加工前ELM応答文字列からUDSメッセージ列を再構成します。
    ///
    /// 責務: `ATH0`/`ATH1` の単一・マルチフレーム4形式を判別し、パディング除去済みUDSペイロードと異常兆候を返します。
    /// - Parameter response: プロンプトを除くELM/STN応答文字列。
    /// - Returns: 再構成済みUDSメッセージ列とステータス検出フラグ。
    func assemble(_ response: String) -> AssemblyResult {
        var state = AssemblyState()
        for line in ELM327ResponseLines.normalizedLines(of: response) {
            processLine(line, state: &state)
        }
        if state.ath0Buffer != nil || !state.ath1Buffers.isEmpty {
            state.hasMalformedFrame = true
        }
        return AssemblyResult(
            messages: state.messages,
            sawNoData: state.sawNoData,
            sawRejection: state.sawRejection,
            hasMalformedFrame: state.hasMalformedFrame
        )
    }

    /// 正規化済み1行をステータス・ISO-TPフレームとして状態へ反映します。
    ///
    /// 責務: 1行の種類を判別し、対応するフレーム再構成または異常フラグ更新を行います。
    /// - Parameters:
    ///   - line: トリム・大文字化済みの非空行。
    ///   - state: 累積中の解析状態。
    private func processLine(_ line: String, state: inout AssemblyState) {
        if classifyStatusLine(line, state: &state) { return }
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        if let indexedFrame = parseATH0IndexedLine(tokens) {
            appendATH0IndexedFrame(indexedFrame, state: &state)
            return
        }
        if let length = parseATH0LengthLine(tokens) {
            if state.ath0Buffer != nil { state.hasMalformedFrame = true }
            state.ath0Buffer = ATH0MultiFrameBuffer(expectedLength: length)
            return
        }
        if let ath1Frame = parseATH1FrameLine(tokens) {
            invalidateOpenATH0Buffer(state: &state)
            applyATH1Frame(canID: ath1Frame.canID, frameBytes: ath1Frame.frameBytes, state: &state)
            return
        }
        invalidateOpenATH0Buffer(state: &state)
        if let singleBytes = parseATH0SingleLineBytes(tokens) {
            state.messages.append(Message(canID: nil, payload: singleBytes))
            return
        }
        state.hasMalformedFrame = true
    }

    /// `SEARCHING` / `NO DATA` / 拒否キーワード行を判別します。
    ///
    /// 責務: 非フレーム行を消費して状態フラグを更新し、フレーム解析対象から除外します。
    /// - Parameters:
    ///   - line: 正規化済み1行。
    ///   - state: 累積中の解析状態。
    /// - Returns: ステータス行として処理済みの場合は `true`。
    private func classifyStatusLine(_ line: String, state: inout AssemblyState) -> Bool {
        if line.contains("SEARCHING") || line == "OK" { return true }
        if line.contains("NO DATA") {
            state.sawNoData = true
            return true
        }
        if Self.rejectionKeywords.contains(where: line.contains) {
            state.sawRejection = true
            return true
        }
        return false
    }

    /// `ATH0` マルチフレームの総長行（3桁HEX単一トークン）を解析します。
    ///
    /// 責務: 例 `009` のような有効な総長行を正の整数バイト長へ変換します。
    /// - Parameter tokens: 空白分割トークン列。
    /// - Returns: 1以上の宣言総長。該当しない場合は `nil`。
    private func parseATH0LengthLine(_ tokens: [String]) -> Int? {
        guard tokens.count == 1,
              tokens[0].count == 3,
              isASCIIHex(tokens[0][...]),
              let length = Int(tokens[0], radix: 16),
              length > 0 else {
            return nil
        }
        return length
    }

    /// `ATH0` マルチフレームの `0: ...` 形式データ行を解析します。
    ///
    /// 責務: コロン付きフレーム番号と後続HEXバイト列を抽出します。
    /// - Parameter tokens: 空白分割トークン列。
    /// - Returns: フレーム番号とバイト列。該当しない場合は `nil`。
    private func parseATH0IndexedLine(_ tokens: [String]) -> (index: Int, bytes: [UInt8])? {
        guard let head = tokens.first, let colonIndex = head.firstIndex(of: ":") else { return nil }
        let indexPart = head[..<colonIndex]
        guard indexPart.count == 1, isASCIIHex(indexPart), let index = Int(indexPart, radix: 16) else {
            return nil
        }
        let inlineHex = head[head.index(after: colonIndex)...]
        var bytes: [UInt8] = []
        if !inlineHex.isEmpty {
            guard let inlineBytes = splitEvenHexBytes(inlineHex) else { return nil }
            bytes.append(contentsOf: inlineBytes)
        }
        guard let trailingBytes = parseHexTokens(tokens.dropFirst()) else { return nil }
        bytes.append(contentsOf: trailingBytes)
        guard !bytes.isEmpty else { return nil }
        return (index, bytes)
    }

    /// `ATH0` マルチフレーム継続行の連番連続性を検証し、総長到達時に確定します。
    ///
    /// 責務: 期待フレーム番号と一致するバイト群だけを連結し、総長 `L` でパディングを切り落とします。
    /// - Parameters:
    ///   - frame: 解析済みフレーム番号とバイト列。
    ///   - state: 累積中の解析状態。
    private func appendATH0IndexedFrame(_ frame: (index: Int, bytes: [UInt8]), state: inout AssemblyState) {
        guard var buffer = state.ath0Buffer, frame.index == buffer.expectedIndex else {
            state.ath0Buffer = nil
            state.hasMalformedFrame = true
            return
        }
        buffer.bytes.append(contentsOf: frame.bytes)
        buffer.expectedIndex = (buffer.expectedIndex + 1) & 0x0F
        if buffer.bytes.count >= buffer.expectedLength {
            let payload = Array(buffer.bytes.prefix(buffer.expectedLength))
            state.messages.append(Message(canID: nil, payload: payload))
            state.ath0Buffer = nil
        } else {
            state.ath0Buffer = buffer
        }
    }

    /// 未完了の `ATH0` マルチフレームが残っていれば破損マークして破棄します。
    ///
    /// 責務: 別形式行の割込みによる途中途切れを不正フレームとして記録します。
    /// - Parameter state: 累積中の解析状態。
    private func invalidateOpenATH0Buffer(state: inout AssemblyState) {
        guard state.ath0Buffer != nil else { return }
        state.ath0Buffer = nil
        state.hasMalformedFrame = true
    }

    /// `ATH1` フレーム行（先頭が11bitまたは29bit CAN ID）を解析します。
    ///
    /// 責務: 先頭CAN IDの範囲と後続1〜8バイトのデータ長・HEX妥当性を検証します。
    /// - Parameter tokens: 空白分割トークン列。
    /// - Returns: CAN IDと生CANデータバイト列。該当しない場合は `nil`。
    private func parseATH1FrameLine(_ tokens: [String]) -> (canID: UInt32, frameBytes: [UInt8])? {
        guard tokens.count >= 2 else { return nil }
        let headerToken = tokens[0]
        guard isASCIIHex(headerToken[...]), let canID = UInt32(headerToken, radix: 16) else { return nil }
        let is11Bit = headerToken.count == 3 && canID <= 0x7FF
        let is29Bit = headerToken.count == 8 && canID <= 0x1FFF_FFFF
        guard is11Bit || is29Bit,
              let frameBytes = parseHexTokens(tokens.dropFirst()),
              (1...8).contains(frameBytes.count) else {
            return nil
        }
        return (canID, frameBytes)
    }

    /// `ATH1` 生CANフレームをISO-TP PCIに従って単一・マルチフレームとして処理します。
    ///
    /// 責務: CAN ID単位のグルーピング、`SF_DL` 切り出し、`10 XX` / `21..20` 連番検証を実行します。
    /// - Parameters:
    ///   - canID: 送信元ECUのCAN ID。
    ///   - frameBytes: CANデータバイト列（1〜8バイト）。
    ///   - state: 累積中の解析状態。
    private func applyATH1Frame(canID: UInt32, frameBytes: [UInt8], state: inout AssemblyState) {
        let pci = frameBytes[0]
        let frameType = pci >> 4
        switch frameType {
        case 0x0:
            let singleLength = Int(pci & 0x0F)
            guard (1...7).contains(singleLength), frameBytes.count >= 1 + singleLength else {
                state.hasMalformedFrame = true
                return
            }
            let payload = Array(frameBytes[1..<(1 + singleLength)])
            state.messages.append(Message(canID: canID, payload: payload))
        case 0x1:
            applyATH1FirstFrame(canID: canID, frameBytes: frameBytes, state: &state)
        case 0x2:
            applyATH1ConsecutiveFrame(canID: canID, frameBytes: frameBytes, state: &state)
        case 0x3:
            break
        default:
            state.hasMalformedFrame = true
        }
    }

    /// `ATH1` ISO-TP First Frame (`10 XX ...`) を開始します。
    ///
    /// 責務: 12bit総長 `L` を検証し、CAN ID別のマルチフレームバッファを初期化します。
    /// - Parameters:
    ///   - canID: 送信元ECUのCAN ID。
    ///   - frameBytes: CANデータバイト列。
    ///   - state: 累積中の解析状態。
    private func applyATH1FirstFrame(canID: UInt32, frameBytes: [UInt8], state: inout AssemblyState) {
        guard frameBytes.count >= 2 else {
            state.hasMalformedFrame = true
            return
        }
        let totalLength = (Int(frameBytes[0] & 0x0F) << 8) | Int(frameBytes[1])
        guard totalLength > 0 else {
            state.hasMalformedFrame = true
            return
        }
        if state.ath1Buffers[canID] != nil { state.hasMalformedFrame = true }
        let initialData = Array(frameBytes.dropFirst(2))
        if initialData.count >= totalLength {
            state.messages.append(Message(canID: canID, payload: Array(initialData.prefix(totalLength))))
            state.ath1Buffers[canID] = nil
        } else {
            state.ath1Buffers[canID] = ATH1MultiFrameBuffer(expectedLength: totalLength, bytes: initialData)
        }
    }

    /// `ATH1` ISO-TP Consecutive Frame (`21..2F..20`) を連結・検証します。
    ///
    /// 責務: CAN IDごとのシーケンス番号連続性を検証し、総長 `L` 到達時にパディングを除去して確定します。
    /// - Parameters:
    ///   - canID: 送信元ECUのCAN ID。
    ///   - frameBytes: CANデータバイト列。
    ///   - state: 累積中の解析状態。
    private func applyATH1ConsecutiveFrame(canID: UInt32, frameBytes: [UInt8], state: inout AssemblyState) {
        let sequence = Int(frameBytes[0] & 0x0F)
        guard var buffer = state.ath1Buffers[canID], sequence == buffer.expectedSequence else {
            state.ath1Buffers[canID] = nil
            state.hasMalformedFrame = true
            return
        }
        buffer.bytes.append(contentsOf: frameBytes.dropFirst(1))
        buffer.expectedSequence = (buffer.expectedSequence + 1) & 0x0F
        if buffer.bytes.count >= buffer.expectedLength {
            let payload = Array(buffer.bytes.prefix(buffer.expectedLength))
            state.messages.append(Message(canID: canID, payload: payload))
            state.ath1Buffers[canID] = nil
        } else {
            state.ath1Buffers[canID] = buffer
        }
    }

    /// `ATH0` 単一フレーム行を独立したバイト列へ変換します。
    ///
    /// 責務: 2桁HEXトークン列または空白なし偶数桁HEX行を単一UDSメッセージのバイト列へ変換します。
    /// - Parameter tokens: 空白分割トークン列。
    /// - Returns: 1行分のバイト列。HEX行でなければ `nil`。
    private func parseATH0SingleLineBytes(_ tokens: [String]) -> [UInt8]? {
        guard !tokens.isEmpty else { return nil }
        if tokens.count == 1, tokens[0].count >= 2, tokens[0].count.isMultiple(of: 2) {
            return splitEvenHexBytes(tokens[0][...])
        }
        guard tokens.allSatisfy({ $0.count == 2 && isASCIIHex($0[...]) }) else { return nil }
        return tokens.compactMap { UInt8($0, radix: 16) }
    }

    /// トークン列をHEXバイト列へ変換します。
    ///
    /// 責務: すべて2桁HEX、または単一偶数桁HEXトークンの場合だけバイト列へ変換します。
    /// - Parameter tokens: 解析するトークン切片。
    /// - Returns: バイト列。不正トークンがあれば `nil`。
    private func parseHexTokens(_ tokens: ArraySlice<String>) -> [UInt8]? {
        guard !tokens.isEmpty else { return nil }
        if tokens.count == 1, let single = tokens.first, single.count >= 2, single.count.isMultiple(of: 2) {
            return splitEvenHexBytes(single[...])
        }
        var result: [UInt8] = []
        result.reserveCapacity(tokens.count)
        for token in tokens {
            guard token.count == 2, isASCIIHex(token[...]), let byte = UInt8(token, radix: 16) else {
                return nil
            }
            result.append(byte)
        }
        return result
    }

    /// 偶数桁の連続HEX文字列を2桁ずつバイトへ分解します。
    ///
    /// 責務: 空白なしHEX文字列を先頭から2文字ずつバイト配列へ変換します。
    /// - Parameter hex: 偶数桁のHEX文字列切片。
    /// - Returns: バイト配列。非HEX文字や奇数桁なら `nil`。
    private func splitEvenHexBytes(_ hex: Substring) -> [UInt8]? {
        guard !hex.isEmpty, hex.count.isMultiple(of: 2), isASCIIHex(hex) else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(hex.count / 2)
        var cursor = hex.startIndex
        while cursor < hex.endIndex {
            let next = hex.index(cursor, offsetBy: 2)
            guard let byte = UInt8(hex[cursor..<next], radix: 16) else { return nil }
            bytes.append(byte)
            cursor = next
        }
        return bytes
    }

    /// 文字列切片がASCII 16進文字だけで構成されるか判定します。
    ///
    /// 責務: 全角文字や符号を排除し、`0-9` / `A-F` / `a-f` だけを受理します。
    /// - Parameter text: 判定対象の文字列切片。
    /// - Returns: 空でなくすべてASCII 16進文字なら `true`。
    private func isASCIIHex(_ text: Substring) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "0"..."9", "A"..."F", "a"..."f": true
            default: false
            }
        }
    }
}
