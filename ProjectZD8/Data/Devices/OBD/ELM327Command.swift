import Foundation
import ZD8Domain

/// ELM/STNへ送信できる読取専用コマンドの符号化契約です。
protocol ELM327CommandEncoding: Sendable {
    /// 未加工観測で使用する安定要求識別子です。
    var requestID: String { get }
    /// 復帰文字を付けた送信用ASCIIデータです。
    var encodedData: Data { get }
}

/// 車両識別、アダプター種別判定、CANバス受信監視で許可する固定ELM/STNコマンドです。
///
/// いずれも車両ECUへ書込みを行わず、アダプター設定の変更か読取り・受信監視だけを要求します。
enum ELM327Command: String, CaseIterable, Sendable, ELM327CommandEncoding {
    /// アダプターを既知の初期状態へ戻します。
    case reset = "ATZ"
    /// コマンドエコーを無効化します。
    case echoOff = "ATE0"
    /// 応答の改行追加を無効化します。
    case linefeedsOff = "ATL0"
    /// 応答バイト間の空白を有効化します。
    case spacesOn = "ATS1"
    /// 応答ヘッダー表示を無効化します。
    case headersOff = "ATH0"
    /// 法定OBDプロトコルの自動選択を有効化します。
    case automaticProtocol = "ATSP0"
    /// アダプター識別文字列を要求します。
    case adapterIdentity = "ATI"
    /// 現在選択されたOBDプロトコル記述を要求します。
    case protocolDescription = "ATDP"
    /// 現在選択されたOBDプロトコル番号を要求します（先頭 `A` は自動選択を示します）。
    case protocolDescriptionNumber = "ATDPN"
    /// OBD Service 09 PID 02のVINを要求します。
    case vehicleIdentificationNumber = "0902"
    /// STN系チップの識別文字列を要求します。ELM327系は`?`を返します。
    case stnIdentity = "STI"
    /// CANバス上の全フレームを受信専用で監視します。
    case monitorAll = "ATMA"
    /// 応答ヘッダー(CAN ID)表示を有効化します。
    case headersOn = "ATH1"
    /// STN系チップの拡張受信監視を開始します。
    case stnMonitor = "STM"
    /// CAN受信アドレスフィルタを解除し標準受信へ戻します。
    case clearReceiveAddress = "ATCRA"
    /// ELM327純正/クローン判別の追加プローブとして、プログラマブルパラメーター一覧を要求します。
    ///
    /// 純正ELM327は応答し、多くのクローンは`?`を返すという想定に基づく仮のプローブで、実機では未確認です。
    case programmableParameterSummary = "ATPPS"

    /// 未加工観測で使用する安定要求識別子です。
    var requestID: String { String(describing: self) }

    /// 復帰文字を付けた送信用ASCIIデータです。
    var encodedData: Data { Data((rawValue + "\r").utf8) }
}

/// PID定義DBで許可されたService 01読取コマンドです。
nonisolated struct ELM327CurrentDataCommand: Sendable, ELM327CommandEncoding {
    /// Service/PIDの複合識別子です。
    let request: OBDPIDRequest

    /// 指定Service/PIDが許可済みコマンドに対応する場合だけ生成します。
    ///
    /// 責務: 1件のService/PIDを固定許可リスト内の読取コマンドへ変換します。
    /// - Parameter request: 変換するService/PID。
    init?(request: OBDPIDRequest) {
        guard request.service == 0x01, request.pid <= UInt16(UInt8.max) else { return nil }
        self.request = request
    }

    /// 未加工観測で使用する安定要求識別子です。
    var requestID: String { String(format: "%02X%02X", request.service, UInt8(request.pid)) }

    /// 復帰文字を付けた送信用ASCIIデータです。
    var encodedData: Data { Data((requestID + "\r").utf8) }
}

/// 定義済みの車種専用PIDへ送る読取り専用ELMコマンドです。
nonisolated struct ELM327VehicleSpecificPIDCommand: Sendable, ELM327CommandEncoding {
    /// Service/PIDの複合識別子です。
    let request: OBDPIDRequest

    /// 定義済みの車種専用Service 21またはService 22（UDS DID）を固定します。
    ///
    /// 責務: 1件の専用PID定義を読取り専用コマンドへ変換します。
    /// - Parameter definition: 型式と11bitヘッダーを持つ専用PID定義。
    init?(definition: OBDPIDDefinition) {
        guard definition.isVehicleSpecific,
              let header = definition.header,
              header <= 0x7FF else {
            return nil
        }
        if let responseHeader = definition.responseHeader, responseHeader > 0x7FF {
            return nil
        }
        switch definition.service {
        case 0x21:
            guard definition.pid <= UInt16(UInt8.max) else { return nil }
        case 0x22:
            break
        default:
            return nil
        }
        request = definition.request
    }

    /// 未加工観測で使用する安定要求識別子です。
    var requestID: String {
        if request.service == 0x22 {
            return String(format: "%02X%04X", request.service, request.pid)
        }
        return String(format: "%02X%02X", request.service, UInt8(request.pid))
    }

    /// 復帰文字を付けた送信用ASCIIデータです。
    var encodedData: Data { Data((requestID + "\r").utf8) }
}

/// ELMの11bit送信ヘッダーを検証済みCAN IDへ切り替えます。
nonisolated struct ELM327TransmitHeaderCommand: Sendable, ELM327CommandEncoding {
    /// 設定する11bit CAN IDです。
    let header: UInt16

    /// 11bit範囲の送信ヘッダーだけを受理します。
    ///
    /// 責務: 1件の11bit CAN IDをELM送信ヘッダー設定へ変換します。
    /// - Parameter header: 設定するCAN ID。
    init?(header: UInt16) {
        guard header <= 0x7FF else { return nil }
        self.header = header
    }

    /// 未加工観測で使用する安定要求識別子です。
    var requestID: String { String(format: "ATSH%03X", header) }

    /// 復帰文字を付けた送信用ASCIIデータです。
    var encodedData: Data { Data((requestID + "\r").utf8) }
}
