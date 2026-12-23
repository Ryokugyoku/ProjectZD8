import Foundation

/// NHTSA vPIC 車両情報照会のリクエストを表す DTO です。
nonisolated struct NHTSAVPICVehicleLookupRequest: Sendable, Equatable {
    /// 照会対象の 17 桁 VIN。
    let vin: String
    /// VIN を外部 API へ送信する明示的許可フラグ（既定は安全側の `false`）。
    let allowVINTransmission: Bool

    /// NHTSA vPIC 照会リクエストを生成します。
    ///
    /// 責務: VIN と送信許可フラグ（既定 `false`）を保持します。
    /// - Parameters:
    ///   - vin: 17 桁の車台番号（VIN）。
    ///   - allowVINTransmission: 外部送信を許可する場合のみ `true`。既定は `false`。
    init(vin: String, allowVINTransmission: Bool = false) {
        self.vin = vin
        self.allowVINTransmission = allowVINTransmission
    }
}
