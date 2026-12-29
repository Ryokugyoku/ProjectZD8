import Foundation
import ZD8Domain

/// Service 02（フリーズフレーム）の 3 バイトヘッダ応答から生バイト列のみを抽出する専用パーサです。
///
/// 層境界方針により、数値化（`OBDPIDPayloadDecoder`）や PID 定義 DB シード（`StandardOBDPIDSeed`）には一切依存しません。
nonisolated struct ELM327FreezeFrameResponseParser: Sendable {
    /// Service 02 要求バイト値です。
    private static let requestServiceByte: UInt8 = 0x02
    /// Service 02 正応答バイト値です。
    private static let responseServiceByte: UInt8 = 0x42

    /// 指定した PID・フレーム番号に対する Service 02 応答を生バイト記録へ解析します。
    ///
    /// 責務: `[42, <PID>, <FrameNo>, <Data...>]` 形式の 3 バイトヘッダを厳密検証し、生データバイト列またはエラー分類を返します。
    /// - Parameters:
    ///   - response: プロンプトを除いた加工前 ELM/STN 応答文字列。
    ///   - pid: 要求した標準 OBD-II PID 番号。
    ///   - frameNumber: 要求したフリーズフレーム番号（既定は `0x00`）。
    ///   - expectedResponseHeader: `ATH1` 時に照合を絞る期待応答 CAN ID（未指定時は `nil`）。
    /// - Returns: PID 番号と生応答ステータスを保持した `FreezeFrameRawReading`。
    func parseReading(
        _ response: String,
        pid: UInt8,
        frameNumber: UInt8 = ELM327DiagnosticCommand.defaultFreezeFrameNumber,
        expectedResponseHeader: UInt16? = nil
    ) -> FreezeFrameRawReading {
        let status = parseStatus(
            response,
            pid: pid,
            frameNumber: frameNumber,
            expectedResponseHeader: expectedResponseHeader
        )
        return FreezeFrameRawReading(pid: pid, status: status)
    }

    /// 指定した PID・フレーム番号に対する Service 02 応答の生ステータスを判定します。
    ///
    /// 責務: 正応答ヘッダの一致・NRC `7F`・`NO DATA`・拒否・形式不正を切り分け、生ペイロード抽出のみを行います。
    /// - Parameters:
    ///   - response: プロンプトを除いた加工前 ELM/STN 応答文字列。
    ///   - pid: 要求した標準 OBD-II PID 番号。
    ///   - frameNumber: 要求したフリーズフレーム番号。
    ///   - expectedResponseHeader: `ATH1` 時の期待応答 CAN ID（未指定時は `nil`）。
    /// - Returns: 抽出された生バイト列または明示的エラー状態。
    func parseStatus(
        _ response: String,
        pid: UInt8,
        frameNumber: UInt8 = ELM327DiagnosticCommand.defaultFreezeFrameNumber,
        expectedResponseHeader: UInt16? = nil
    ) -> FreezeFrameRawPIDStatus {
        let sanitizedResponse = stripBusInitOKLines(from: response)
        let assembly = ELM327ISOTPFrameAssembler().assemble(sanitizedResponse)
        let candidates = filteredMessages(assembly.messages, expectedResponseHeader: expectedResponseHeader)

        for message in candidates {
            if let payload = positivePayload(from: message.payload, pid: pid, frameNumber: frameNumber) {
                return .rawPayload(payload)
            }
        }
        let payloads = candidates.map(\.payload)
        if let nrc = ELM327NegativeResponseParser().resolve(
            from: payloads,
            requestedService: Self.requestServiceByte
        ) {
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

    /// `02 02 00` の加工前応答からフリーズフレーム記録契機（トリガー）故障コードをデコードします。
    ///
    /// 責務: `42 02 00 <Hi> <Lo>` 応答から `0x0000` を除いた SAE J2012 5 文字コード文字列を抽出します。
    /// - Parameters:
    ///   - response: `02 02 00` に対する加工前応答文字列。
    ///   - frameNumber: 要求したフリーズフレーム番号（既定は `0x00`）。
    ///   - expectedResponseHeader: `ATH1` 時の期待応答 CAN ID（未指定時は `nil`）。
    /// - Returns: デコードされた 5 文字故障コード。未取得・`0x0000`・形式不正時は `nil`。
    func parseTriggerDTCCode(
        _ response: String,
        frameNumber: UInt8 = ELM327DiagnosticCommand.defaultFreezeFrameNumber,
        expectedResponseHeader: UInt16? = nil
    ) -> String? {
        let status = parseStatus(
            response,
            pid: ELM327DiagnosticCommand.freezeFrameTriggerDTCPID,
            frameNumber: frameNumber,
            expectedResponseHeader: expectedResponseHeader
        )
        guard let rawPayload = status.rawPayload else { return nil }
        return decodeTriggerDTCCode(from: rawPayload)
    }

    /// 抽出済みの `02 02 00` 生ペイロードからトリガー故障コードをデコードします。
    ///
    /// 責務: 先頭 2 バイトを SAE J2012 コード文字列へ変換し、`0x0000` または 2 バイト未満を `nil` とします。
    /// - Parameter rawPayload: `[42, 02, 00]` を除いた生データバイト列。
    /// - Returns: 5 文字の SAE J2012 コード文字列。`0x0000` または長不足時は `nil`。
    func decodeTriggerDTCCode(from rawPayload: [UInt8]) -> String? {
        guard rawPayload.count >= 2 else { return nil }
        return DiagnosticTroubleCodeDecoderPolicy.decodeCodeString(
            highByte: rawPayload[0],
            lowByte: rawPayload[1]
        )
    }

    /// `ATH1` メッセージを期待応答 CAN ID で絞り込みます。
    ///
    /// 責務: `ATH0`（CAN ID なし）は通過させ、期待ヘッダー指定時のみ別 ECU の応答を除外します。
    /// - Parameters:
    ///   - messages: 再構成済み UDS メッセージ列。
    ///   - expectedResponseHeader: 期待する 11bit 応答 CAN ID。
    /// - Returns: 照合対象のメッセージ列。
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

    /// UDS ペイロード先頭から Service 02 の 3 バイトヘッダを検証して生データを取り出します。
    ///
    /// 責務: `[0x42, pid, frameNumber]` の完全一致と 1 バイト以上のデータ存在を検証します。
    /// - Parameters:
    ///   - udsBytes: CAN ID と PCI を除去済みの UDS ペイロード。
    ///   - pid: 期待する PID 番号。
    ///   - frameNumber: 期待するフリーズフレーム番号。
    /// - Returns: 3 バイトヘッダ直後の生データバイト列。不一致またはデータ空時は `nil`。
    private func positivePayload(
        from udsBytes: [UInt8],
        pid: UInt8,
        frameNumber: UInt8
    ) -> [UInt8]? {
        guard udsBytes.count >= 4,
              udsBytes[0] == Self.responseServiceByte,
              udsBytes[1] == pid,
              udsBytes[2] == frameNumber else {
            return nil
        }
        return Array(udsBytes.dropFirst(3))
    }

    /// 非 CAN 初期化成功行（`BUS INIT: ... OK`）をフレーム組み立て前から除外します。
    ///
    /// 責務: `ELM327ISOTPFrameAssembler` が `BUS INIT: ... OK` を不正行扱いしないよう無害なステータス行だけを取り除きます。
    /// - Parameter response: 加工前応答文字列。
    /// - Returns: `BUS INIT: ... OK` 行を除外した改行区切り文字列。
    private func stripBusInitOKLines(from response: String) -> String {
        let filtered = ELM327ResponseLines.normalizedLines(of: response).filter { line in
            !(line.hasPrefix("BUS INIT:") && line.hasSuffix("OK"))
        }
        return filtered.joined(separator: "\n")
    }
}
