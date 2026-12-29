import Foundation
import ZD8Domain

/// ELM/STN 応答文字列から OBD-II 故障コード（Service 03 / 07 / 0A）をプロトコル別に解析します。
nonisolated struct ELM327DTCResponseParser: Sendable {
    /// 正応答メッセージ 1 件分のデコード結果です。
    private enum PositiveDecodeResult {
        case decoded([DiagnosticTroubleCode])
        case failed(DiagnosticECUErrorReason)
    }

    /// CAN 解析の途中集約状態です。
    private struct ParseAccumulator {
        var codes: [DiagnosticTroubleCode] = []
        var partialFailures: [DiagnosticECUFailure] = []
        var positiveECUCount = 0
        var positiveCanIDs: Set<UInt32> = []
        var failedCanIDs: Set<UInt32> = []
        var hasAnonymousPositive = false
        var confirmedNegativePayloads: [[UInt8]] = []
        var pendingNegativeEntries: [(canID: UInt32?, payload: [UInt8])] = []
        var sawNoData = false
        var sawRejection = false
        var hasMalformedFrame = false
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

    /// 加工前応答文字列をプロトコル系統に応じて故障コード読取結果へ解析します。
    ///
    /// 責務: CAN（ISO-TP＋件数バイト）と非 CAN（件数バイトなし行解析）を分岐し、正応答と負応答・無応答・通信異常を厳密分離します。
    /// - Parameters:
    ///   - response: プロンプトを除いた加工前 ELM/STN 応答文字列。
    ///   - kind: 要求した DTC サービス種別（03 / 07 / 0A）。
    ///   - protocolFamily: `ATDPN` 等で判定したプロトコル系統。
    /// - Returns: 構造化されたサービス読取結果。
    func parse(
        _ response: String,
        kind: DiagnosticTroubleCodeKind,
        protocolFamily: ELM327ProtocolFamily
    ) -> DiagnosticServiceReadOutcome {
        let effectiveFamily = resolveProtocolFamily(
            for: response,
            kind: kind,
            declaredFamily: protocolFamily
        )
        switch effectiveFamily {
        case .can:
            return parseCAN(response, kind: kind)
        case .nonCAN:
            return parseNonCAN(response, kind: kind)
        case .unknown:
            return parseCAN(response, kind: kind)
        }
    }

    /// `unknown` プロトコル時に応答文字列の書式から CAN / 非 CAN を推定します。
    ///
    /// 責務: `ATDPN` で系統が確定しない場合のみ、ヘッダ形式やデータ長奇偶から安全な解析経路を選択します。
    /// - Parameters:
    ///   - response: 加工前応答文字列。
    ///   - kind: 要求した DTC サービス種別。
    ///   - declaredFamily: 宣言されたプロトコル系統。
    /// - Returns: 解析に使用するプロトコル系統。
    private func resolveProtocolFamily(
        for response: String,
        kind: DiagnosticTroubleCodeKind,
        declaredFamily: ELM327ProtocolFamily
    ) -> ELM327ProtocolFamily {
        guard declaredFamily == .unknown else { return declaredFamily }
        let lines = ELM327ResponseLines.normalizedLines(of: response)
        if lines.contains(where: isBusInitOKLine) {
            return .nonCAN
        }
        let assembly = ELM327ISOTPFrameAssembler().assemble(response)
        if assembly.messages.contains(where: { $0.canID != nil || $0.payload.count > 7 }) {
            return .can
        }
        let hasOddPositiveRow = lines.compactMap(parseHexBytes(from:)).contains { bytes in
            bytes.first == kind.responseServiceByte && !bytes.count.isMultiple(of: 2)
        }
        return hasOddPositiveRow ? .nonCAN : .can
    }

    /// ISO 15765-4 CAN フォーマット（ISO-TP 単一/マルチフレーム＋件数バイト）を解析します。
    ///
    /// 責務: 複数 ECU のフレーム再構成・件数整合・`0x0000` 除外・部分異常の切り分けを行います。
    /// - Parameters:
    ///   - response: 加工前応答文字列。
    ///   - kind: 要求した DTC サービス種別。
    /// - Returns: CAN 応答の読取結果。
    private func parseCAN(
        _ response: String,
        kind: DiagnosticTroubleCodeKind
    ) -> DiagnosticServiceReadOutcome {
        let assembly = ELM327ISOTPFrameAssembler().assemble(response)
        var state = ParseAccumulator(
            sawNoData: assembly.sawNoData,
            sawRejection: assembly.sawRejection,
            hasMalformedFrame: assembly.hasMalformedFrame
        )
        for message in assembly.messages {
            processMessage(
                payload: message.payload,
                canID: message.canID,
                kind: kind,
                hasCountByte: true,
                state: &state
            )
        }
        return finalizeOutcome(state: state, requestedService: kind.requestServiceByte)
    }

    /// 非 CAN フォーマット（件数バイトなし・複数行対応）を解析します。
    ///
    /// 責務: ステータス行を前処理で除外し、件数バイトなしの正応答・負応答・破損行を分類します。
    /// - Parameters:
    ///   - response: 加工前応答文字列。
    ///   - kind: 要求した DTC サービス種別。
    /// - Returns: 非 CAN 応答の読取結果。
    private func parseNonCAN(
        _ response: String,
        kind: DiagnosticTroubleCodeKind
    ) -> DiagnosticServiceReadOutcome {
        var state = ParseAccumulator()
        for line in ELM327ResponseLines.normalizedLines(of: response) {
            if classifyNonCANStatusLine(line, state: &state) {
                continue
            }
            guard let bytes = parseHexBytes(from: line), !bytes.isEmpty else {
                state.hasMalformedFrame = true
                continue
            }
            processMessage(
                payload: bytes,
                canID: nil,
                kind: kind,
                hasCountByte: false,
                state: &state
            )
        }
        return finalizeOutcome(state: state, requestedService: kind.requestServiceByte)
    }

    /// 非 CAN 応答の非 HEX ステータス行を分類します。
    ///
    /// 責務: `SEARCHING` / `BUS INIT: ... OK` / `OK` をスキップし、`NO DATA` や拒否行を状態へ記録します。
    /// - Parameters:
    ///   - line: 正規化済み 1 行。
    ///   - state: 累積中の解析状態。
    /// - Returns: ステータス行として処理済みの場合は `true`。
    private func classifyNonCANStatusLine(_ line: String, state: inout ParseAccumulator) -> Bool {
        if line.contains("SEARCHING") || line == "OK" || isBusInitOKLine(line) {
            return true
        }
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

    /// 1 件の UDS メッセージまたは非 CAN 応答行を正応答・負応答・破損へ振り分けます。
    ///
    /// 責務: サービス応答バイトと否定応答 `7F` を判定し、累積状態へコードまたは部分失敗を記録します。
    /// - Parameters:
    ///   - payload: 1 メッセージまたは 1 行のバイト列。
    ///   - canID: `ATH1` 時の送信元 ECU CAN ID。
    ///   - kind: 要求した DTC サービス種別。
    ///   - hasCountByte: CAN 仕様の件数バイトを含むかどうか。
    ///   - state: 累積中の解析状態。
    private func processMessage(
        payload: [UInt8],
        canID: UInt32?,
        kind: DiagnosticTroubleCodeKind,
        hasCountByte: Bool,
        state: inout ParseAccumulator
    ) {
        if payload.first == kind.responseServiceByte {
            let decodedResult = hasCountByte
                ? decodeCANPayload(payload, kind: kind, canID: canID)
                : decodeNonCANPayload(payload, kind: kind)
            recordPositiveAttempt(decodedResult, canID: canID, state: &state)
            return
        }
        if let nrc = ELM327NegativeResponseParser().parse(payload, requestedService: kind.requestServiceByte) {
            recordNegativeResponse(nrc: nrc, payload: payload, canID: canID, state: &state)
            return
        }
        state.hasMalformedFrame = true
        recordECUError(canID: canID, reason: .malformed, state: &state)
    }

    /// 正応答デコード結果を累積状態へ反映します。
    ///
    /// 責務: デコード成功時はコードと正応答 ECU 記録を保持し、形式不整合時は失敗 ECU として記録します。
    /// - Parameters:
    ///   - result: 1 メッセージ分のデコード結果。
    ///   - canID: 送信元 ECU CAN ID。
    ///   - state: 累積中の解析状態。
    private func recordPositiveAttempt(
        _ result: PositiveDecodeResult,
        canID: UInt32?,
        state: inout ParseAccumulator
    ) {
        switch result {
        case .decoded(let decoded):
            state.codes.append(contentsOf: decoded)
            state.positiveECUCount += 1
            if let canID {
                state.positiveCanIDs.insert(canID)
            } else {
                state.hasAnonymousPositive = true
            }
        case .failed(let reason):
            state.hasMalformedFrame = true
            recordECUError(canID: canID, reason: reason, state: &state)
        }
    }

    /// UDS 否定応答を保留中（`0x78`）と確定 NRC に分けて記録します。
    ///
    /// 責務: `0x78` 応答の後に同一 ECU が正応答を返すケースを許容しつつ、確定 NRC を失敗記録へ残します。
    /// - Parameters:
    ///   - nrc: 抽出された否定応答コード。
    ///   - payload: 元の `7F` ペイロード。
    ///   - canID: 送信元 ECU CAN ID。
    ///   - state: 累積中の解析状態。
    private func recordNegativeResponse(
        nrc: OBDPIDNegativeResponseCode,
        payload: [UInt8],
        canID: UInt32?,
        state: inout ParseAccumulator
    ) {
        if nrc == .responsePending {
            state.pendingNegativeEntries.append((canID: canID, payload: payload))
            return
        }
        state.confirmedNegativePayloads.append(payload)
        recordECUError(canID: canID, reason: .negativeResponse(nrc), state: &state)
    }

    /// ECU 単位の失敗記録を追加します。
    ///
    /// 責務: 失敗リストと失敗済み CAN ID 集合を同期更新します。
    /// - Parameters:
    ///   - canID: 失敗した ECU CAN ID。
    ///   - reason: 失敗理由。
    ///   - state: 累積中の解析状態。
    private func recordECUError(
        canID: UInt32?,
        reason: DiagnosticECUErrorReason,
        state: inout ParseAccumulator
    ) {
        state.partialFailures.append(DiagnosticECUFailure(canID: canID, reason: reason))
        if let canID {
            state.failedCanIDs.insert(canID)
        }
    }

    /// CAN 応答のペイロード（`[responseService, count, ...]`）から DTC 列をデコードします。
    ///
    /// 責務: 件数バイトとデータ長偶奇・宣言件数と実デコード件数の一致を検証し、`0x0000` パディングを除いてデコードします。
    /// - Parameters:
    ///   - payload: CAN 再構成済み UDS ペイロード。
    ///   - kind: 要求した DTC サービス種別。
    ///   - canID: 送信元 ECU CAN ID。
    /// - Returns: デコードされた DTC 配列、または形式不整合理由。
    private func decodeCANPayload(
        _ payload: [UInt8],
        kind: DiagnosticTroubleCodeKind,
        canID: UInt32?
    ) -> PositiveDecodeResult {
        guard payload.count >= 2 else {
            return .failed(.malformed)
        }
        let declaredCount = Int(payload[1])
        guard let decoded = decodeDTCPairs(from: payload.dropFirst(2), kind: kind, ecuCanID: canID),
              decoded.count == declaredCount else {
            return .failed(.malformed)
        }
        return .decoded(decoded)
    }

    /// 非 CAN 応答のペイロード（`[responseService, ...]`、件数バイトなし）から DTC 列をデコードします。
    ///
    /// 責務: サービスバイト直後の 2 バイト単位データ長を検証し、`0x0000` パディングを除いてデコードします。
    /// - Parameters:
    ///   - payload: 非 CAN 1 行分のバイト列。
    ///   - kind: 要求した DTC サービス種別。
    /// - Returns: デコードされた DTC 配列、または形式不整合理由。
    private func decodeNonCANPayload(
        _ payload: [UInt8],
        kind: DiagnosticTroubleCodeKind
    ) -> PositiveDecodeResult {
        guard let decoded = decodeDTCPairs(from: payload.dropFirst(1), kind: kind, ecuCanID: nil) else {
            return .failed(.malformed)
        }
        return .decoded(decoded)
    }

    /// 2 バイトごとの DTC ペア列をデコードします。
    ///
    /// 責務: 偶数バイト長を検証し、`0x0000` パディングを除外した SAE J2012 故障コード一覧を返します。
    /// - Parameters:
    ///   - dataBytes: DTC ペア領域のバイトスライス。
    ///   - kind: 要求した DTC サービス種別。
    ///   - ecuCanID: 送信元 ECU CAN ID。
    /// - Returns: デコード済み配列。奇数余りバイトがある場合は `nil`。
    private func decodeDTCPairs(
        from dataBytes: ArraySlice<UInt8>,
        kind: DiagnosticTroubleCodeKind,
        ecuCanID: UInt32?
    ) -> [DiagnosticTroubleCode]? {
        guard dataBytes.count.isMultiple(of: 2) else { return nil }
        var decoded: [DiagnosticTroubleCode] = []
        var cursor = dataBytes.startIndex
        while cursor < dataBytes.endIndex {
            let next = dataBytes.index(after: cursor)
            if let dtc = DiagnosticTroubleCodeDecoderPolicy.decode(
                highByte: dataBytes[cursor],
                lowByte: dataBytes[next],
                kind: kind,
                ecuCanID: ecuCanID
            ) {
                decoded.append(dtc)
            }
            cursor = dataBytes.index(after: next)
        }
        return decoded
    }

    /// 累積された解析状態から最終的な `DiagnosticServiceReadOutcome` を確定します。
    ///
    /// 責務: 正応答の有無に応じて部分失敗併記または `NO DATA` / NRC / 通信異常への明示分類を行います。
    /// - Parameters:
    ///   - state: 累積中の解析状態。
    ///   - requestedService: 要求 Service バイト値。
    /// - Returns: 最終読取結果。
    private func finalizeOutcome(
        state: ParseAccumulator,
        requestedService: UInt8
    ) -> DiagnosticServiceReadOutcome {
        if state.positiveECUCount > 0 {
            let partialFailures = combinedPartialFailures(from: state)
            return .responded(codes: state.codes, partialFailures: partialFailures)
        }
        let negativePayloads = state.confirmedNegativePayloads + state.pendingNegativeEntries.map(\.payload)
        if let nrc = ELM327NegativeResponseParser().resolve(
            from: negativePayloads,
            requestedService: requestedService
        ) {
            return .negativeResponse(nrc)
        }
        if state.hasMalformedFrame {
            return .malformed
        }
        if state.sawRejection {
            return .rejected
        }
        if state.sawNoData {
            return .noData
        }
        return .malformed
    }

    /// 正応答混在時に記録すべき部分失敗一覧を組み立てます。
    ///
    /// 責務: 未解決の `0x78`・匿名破損フレーム・混在拒否行を漏れなく `partialFailures` へ集約します。
    /// - Parameter state: 累積中の解析状態。
    /// - Returns: 重複を抑えた部分失敗一覧。
    private func combinedPartialFailures(from state: ParseAccumulator) -> [DiagnosticECUFailure] {
        var failures = state.partialFailures
        for entry in state.pendingNegativeEntries where !isPendingResolved(canID: entry.canID, state: state) {
            failures.append(DiagnosticECUFailure(canID: entry.canID, reason: .negativeResponse(.responsePending)))
        }
        if state.hasMalformedFrame && !failures.contains(where: { $0.reason == .malformed }) {
            failures.append(DiagnosticECUFailure(canID: nil, reason: .malformed))
        }
        if state.sawRejection && !failures.contains(where: { $0.reason == .rejected }) {
            failures.append(DiagnosticECUFailure(canID: nil, reason: .rejected))
        }
        return failures
    }

    /// 保留応答（`0x78`）が同一 ECU の後続応答で解決済みか判定します。
    ///
    /// 責務: 同一 CAN ID（`ATH0` 時は匿名正応答）で確定応答が得られた `0x78` を失敗扱いから除外します。
    /// - Parameters:
    ///   - canID: `0x78` を返した ECU CAN ID。
    ///   - state: 累積中の解析状態。
    /// - Returns: 解決済みとみなせる場合は `true`。
    private func isPendingResolved(canID: UInt32?, state: ParseAccumulator) -> Bool {
        guard let canID else { return state.hasAnonymousPositive }
        return state.positiveCanIDs.contains(canID) || state.failedCanIDs.contains(canID)
    }

    /// `BUS INIT: ... OK` の初期化成功ステータス行かどうかを判定します。
    ///
    /// 責務: `BUS INIT: ... ERROR` と区別し、初期化完了通知だけを無視対象として識別します。
    /// - Parameter line: 正規化済み 1 行。
    /// - Returns: 初期化成功通知行なら `true`。
    private func isBusInitOKLine(_ line: String) -> Bool {
        line.hasPrefix("BUS INIT:") && line.hasSuffix("OK")
    }

    /// 1 行の HEX 表現（空白区切りまたは連続偶数桁）をバイト列へ変換します。
    ///
    /// 責務: 非 CAN データ行を厳格に ASCII 16 進バイト配列へ変換します。
    /// - Parameter line: 正規化済み 1 行。
    /// - Returns: バイト配列。非 HEX 文字や不正長がある場合は `nil`。
    private func parseHexBytes(from line: String) -> [UInt8]? {
        let tokens = line.split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return nil }
        if tokens.count == 1, let single = tokens.first {
            return splitEvenHexBytes(single)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(tokens.count)
        for token in tokens {
            guard token.count == 2, isASCIIHex(token), let byte = UInt8(token, radix: 16) else {
                return nil
            }
            bytes.append(byte)
        }
        return bytes
    }

    /// 偶数桁の連続 HEX 文字列を 2 桁ずつバイト配列へ分解します。
    ///
    /// 責務: 空白なし 16 進文字列の妥当性と偶数長を検証してバイト配列へ変換します。
    /// - Parameter hex: 16 進文字列切片。
    /// - Returns: バイト配列。不正文字や奇数長なら `nil`。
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

    /// 文字列切片が ASCII 16 進文字のみで構成されるか判定します。
    ///
    /// 責務: `0-9` / `A-F` / `a-f` 以外の文字混入を排除します。
    /// - Parameter text: 判定対象の文字列切片。
    /// - Returns: 空でなくすべて ASCII 16 進文字なら `true`。
    private func isASCIIHex(_ text: Substring) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "0"..."9", "A"..."F", "a"..."f": true
            default: false
            }
        }
    }
}
