import Foundation
import ZD8Domain

/// UDS ペイロード列から否定応答コード（NRC）を抽出・判定します。
nonisolated struct ELM327NegativeResponseParser: Sendable {
    /// UDS負応答サービス識別子（`0x7F`）です。
    private static let negativeResponseService: UInt8 = 0x7F

    /// 単一UDSペイロードの先頭が要求サービスに対応する否定応答かを判定します。
    ///
    /// 責務: CAN IDとPCIを除去したUDSペイロード先頭位置（`[0x7F, service, nrc]`）だけでNRCを厳密抽出します。
    /// - Parameters:
    ///   - udsPayload: CAN IDとPCIを除去済みのUDSアプリケーション層バイト列。
    ///   - requestedService: 送信したOBD/UDS Service番号。
    /// - Returns: 一致する否定応答が存在する場合は構造化NRC、それ以外は `nil`。
    func parse(_ udsPayload: [UInt8], requestedService: UInt8) -> OBDPIDNegativeResponseCode? {
        guard udsPayload.count >= 3,
              udsPayload[0] == Self.negativeResponseService,
              udsPayload[1] == requestedService else {
            return nil
        }
        return OBDPIDNegativeResponseCode(rawByte: udsPayload[2])
    }

    /// 複数UDSペイロードから最終的な否定応答コードを解決します。
    ///
    /// 責務: `0x78`（`responsePending`）以外の確定NRCを優先し、すべて `0x78` の場合だけ `.responsePending` を返します。
    /// - Parameters:
    ///   - udsPayloads: 再構成済みのUDSペイロード列。
    ///   - requestedService: 送信したOBD/UDS Service番号。
    /// - Returns: 解決した否定応答コード、否定応答が無ければ `nil`。
    func resolve(from udsPayloads: [[UInt8]], requestedService: UInt8) -> OBDPIDNegativeResponseCode? {
        var sawResponsePending = false
        for payload in udsPayloads {
            guard let nrc = parse(payload, requestedService: requestedService) else { continue }
            if nrc == .responsePending {
                sawResponsePending = true
                continue
            }
            return nrc
        }
        return sawResponsePending ? .responsePending : nil
    }
}
