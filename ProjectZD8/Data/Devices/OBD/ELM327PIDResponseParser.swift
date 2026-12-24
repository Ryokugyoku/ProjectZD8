import Foundation
import ZD8Domain

/// ELM/STN の OBD/UDS 応答から正応答データまたは構造化エラー結果を抽出します。
nonisolated struct ELM327PIDResponseParser: Sendable {
    /// 指定Service/PIDの正応答からデータバイトを取り出します。
    ///
    /// 責務: 1件のELM応答を要求と一致する正応答ペイロードへ変換します。
    /// - Parameters:
    ///   - response: プロンプトを除いた加工前応答。
    ///   - request: 期待するService/PID要求。
    /// - Returns: ServiceとPID/DIDを除いたデータバイト列。
    /// - Throws: 拒否応答・NRC・無応答の場合は `.commandRejected`、形式不正の場合は `.malformedResponse`。
    func parse(_ response: String, request: OBDPIDRequest) throws -> [UInt8] {
        switch parseDetailed(response, request: request) {
        case .responded(let payload):
            return payload
        case .noData, .rejected, .negativeResponse:
            throw OBDPIDTelemetryError.commandRejected
        case .malformed:
            throw OBDPIDTelemetryError.malformedResponse
        }
    }

    /// 指定Service/PIDの応答を正応答・NRC・無応答・拒否・形式不正へ詳細分類します。
    ///
    /// 責務: ISO-TP 4形式のフレーム再構成と先頭UDSバイト位置の厳密照合により応答結果を判定します。
    /// - Parameters:
    ///   - response: プロンプトを除いた加工前応答。
    ///   - request: 期待するService/PID/ヘッダー要求。
    ///   - expectedResponseHeader: `ATH1` 時に照合を絞る期待応答CAN ID。未指定時は `nil`。
    /// - Returns: 推測を含まない構造化解析結果。
    func parseDetailed(
        _ response: String,
        request: OBDPIDRequest,
        expectedResponseHeader: UInt16? = nil
    ) -> ELM327PIDParseOutcome {
        let assembly = ELM327ISOTPFrameAssembler().assemble(response)
        let candidateMessages = filteredMessages(assembly.messages, expectedResponseHeader: expectedResponseHeader)

        for message in candidateMessages {
            if let payload = positivePayload(from: message.payload, request: request), !payload.isEmpty {
                return .responded(payload)
            }
        }
        let payloads = candidateMessages.map(\.payload)
        if let nrc = ELM327NegativeResponseParser().resolve(from: payloads, requestedService: request.service) {
            return .negativeResponse(nrc)
        }
        if assembly.hasMalformedFrame || !assembly.messages.isEmpty {
            return .malformed
        }
        if assembly.sawRejection {
            return .rejected
        }
        if assembly.sawNoData {
            return .noData
        }
        return .malformed
    }

    /// `ATH1` メッセージのCAN IDが期待応答ヘッダーと一致するものを優先抽出します。
    ///
    /// 責務: `ATH0`（CAN IDなし）は通過させ、`ATH1` かつ期待ヘッダー指定時は別ECU応答を除外します。
    /// - Parameters:
    ///   - messages: 再構成済みのUDSメッセージ列。
    ///   - expectedResponseHeader: 期待する11bit応答CAN ID。
    /// - Returns: 照合対象メッセージ列。
    private func filteredMessages(
        _ messages: [ELM327ISOTPFrameAssembler.Message],
        expectedResponseHeader: UInt16?
    ) -> [ELM327ISOTPFrameAssembler.Message] {
        guard let expectedResponseHeader else { return messages }
        return messages.filter { message in
            guard let canID = message.canID else { return true }
            return canID == UInt32(expectedResponseHeader)
        }
    }

    /// 再構成済みUDSペイロード先頭から正応答データバイトを取り出します。
    ///
    /// 責務: Service `0x22`（2バイトDID）と `0x01`/`0x21`（1バイトPID）の正応答ヘッダーを先頭位置で厳密検証します。
    /// - Parameters:
    ///   - udsBytes: CAN IDとPCIを除去したUDSペイロード。
    ///   - request: 送信した要求。
    /// - Returns: PID/DID直後のペイロードバイト列。不一致またはヘッダー長不足時は `nil`。
    private func positivePayload(from udsBytes: [UInt8], request: OBDPIDRequest) -> [UInt8]? {
        let responseService = request.service | 0x40
        if request.service == 0x22 || request.pid > UInt16(UInt8.max) {
            let high = UInt8(request.pid >> 8)
            let low = UInt8(request.pid & 0xFF)
            guard udsBytes.count >= 4,
                  udsBytes[0] == responseService,
                  udsBytes[1] == high,
                  udsBytes[2] == low else {
                return nil
            }
            return Array(udsBytes.dropFirst(3))
        }
        let pidByte = UInt8(request.pid & 0xFF)
        guard udsBytes.count >= 3,
              udsBytes[0] == responseService,
              udsBytes[1] == pidByte else {
            return nil
        }
        return Array(udsBytes.dropFirst(2))
    }
}
