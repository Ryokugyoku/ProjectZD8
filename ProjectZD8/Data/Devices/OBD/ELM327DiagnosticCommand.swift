import Foundation
import ZD8Domain

/// OBD-II 故障コード（Service 03 / 07 / 0A）およびフリーズフレーム（Service 02）の読取専用コマンドです。
///
/// 安全方針により、DTC 消去（Service 04）に相当するコマンドは一切表現しません。
nonisolated enum ELM327DiagnosticCommand: Equatable, Hashable, Sendable, ELM327CommandEncoding {
    /// 確定（03）・保留（07）・永続（0A）の故障コード一覧を要求します。
    case troubleCodes(DiagnosticTroubleCodeKind)
    /// フリーズフレーム（Service 02）から指定 PID・フレーム番号のデータを要求します。
    case freezeFrame(pid: UInt8, frameNumber: UInt8 = 0x00)

    /// フリーズフレームの標準対象フレーム番号（フレーム 0）です。
    static let defaultFreezeFrameNumber: UInt8 = 0x00

    /// フリーズフレームのトリガー故障コードを取得する PID 番号（`02 02 00`）です。
    static let freezeFrameTriggerDTCPID: UInt8 = 0x02

    /// トリガー故障コードに続いて取得する標準フリーズフレーム PID 一覧です。
    static let defaultFreezeFramePIDs: [UInt8] = [
        0x04, 0x05, 0x06, 0x07, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F, 0x11
    ]

    /// 読取専用の Service/PID バイト値から診断コマンドを生成します（Service 04 は拒否します）。
    ///
    /// 責務: 許可された読取専用診断サービス（02 / 03 / 07 / 0A）のみをコマンドへ変換し、Service 04 等の変更系を排除します。
    /// - Parameters:
    ///   - service: OBD-II Service 番号。
    ///   - pid: Service 02 時の対象 PID 番号。
    ///   - frameNumber: Service 02 時のフリーズフレーム番号。
    init?(service: UInt8, pid: UInt8 = 0x00, frameNumber: UInt8 = 0x00) {
        if service == 0x02 {
            self = .freezeFrame(pid: pid, frameNumber: frameNumber)
            return
        }
        guard let kind = DiagnosticTroubleCodeKind(requestServiceByte: service) else {
            return nil
        }
        self = .troubleCodes(kind)
    }

    /// 未加工観測で使用する安定要求識別子（16 進コマンド文字列）です。
    var requestID: String {
        switch self {
        case .troubleCodes(let kind):
            return kind.commandText
        case .freezeFrame(let pid, let frameNumber):
            return String(format: "02%02X%02X", pid, frameNumber)
        }
    }

    /// 復帰文字を付けた送信用 ASCII データです。
    var encodedData: Data {
        Data((requestID + "\r").utf8)
    }
}
