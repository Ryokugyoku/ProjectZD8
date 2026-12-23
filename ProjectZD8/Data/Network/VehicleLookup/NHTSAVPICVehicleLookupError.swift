import Foundation

/// NHTSA vPIC クライアントの失敗理由を表します。
nonisolated enum NHTSAVPICVehicleLookupError: Error, Sendable, Equatable {
    /// `allowVINTransmission` が `false` のため外部送信を拒否しました。
    case vinTransmissionNotAllowed
    /// VIN が 17 桁形式（`I`/`O`/`Q` 除外）に一致しません。
    case invalidVINFormat
    /// URL または解決 IP が SSRF 検証で拒否されました。
    case urlValidationFailed(VehicleLookupURLValidationError)
    /// NHTSA API が異常な HTTP ステータスを返しました。
    case httpStatusError(Int)
    /// 応答サイズが上限を超過しました。
    case responseTooLarge
    /// 応答 JSON の解析に失敗しました。
    case decodingFailed
    /// 応答に車両レコードが含まれていませんでした。
    case noResultFound
    /// 通信またはリダイレクト失敗により照会できませんでした。
    case networkFailed
}
