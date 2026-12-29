/// 単一 DTC サービス（03 / 07 / 0A）に対する読取結果の明示的な分類です。
///
/// 不変条件: 正応答が 1 件も無い状態で `NO DATA`・否定応答・通信失敗を `.responded` へ変換しません。
nonisolated public enum DiagnosticServiceReadOutcome: Equatable, Hashable, Codable, Sendable {
    /// 1 つ以上の ECU から正応答を受信しました（`codes` が空なら確定 0 件応答）。
    case responded(codes: [DiagnosticTroubleCode], partialFailures: [DiagnosticECUFailure])
    /// `NO DATA` を受信しました（車両非応答またはプロトコル・ECU 無応答）。
    case noData
    /// すべての応答 ECU から UDS 否定応答（NRC）を受信しました。
    case negativeResponse(OBDPIDNegativeResponseCode)
    /// アダプターがコマンドを拒否しました。
    case rejected
    /// 応答待機中にタイムアウトしました。
    case timedOut
    /// 応答形式・件数・バイト長が不正で解析できませんでした。
    case malformed
    /// 通信トランスポートの障害により取得できませんでした。
    case transportFailure
    /// 当該サービスは車両またはアダプターで非対応です。
    case unsupported

    /// 正応答を受信した状態かどうかです。
    public var isResponded: Bool {
        if case .responded = self {
            return true
        }
        return false
    }

    /// 正応答から取得できた故障コード一覧です（未応答時は空配列）。
    public var codes: [DiagnosticTroubleCode] {
        if case .responded(let codes, _) = self {
            return codes
        }
        return []
    }

    /// 正応答と混在して記録された一部 ECU の失敗一覧です（未応答時は空配列）。
    public var partialFailures: [DiagnosticECUFailure] {
        if case .responded(_, let partialFailures) = self {
            return partialFailures
        }
        return []
    }
}
