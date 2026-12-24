import Foundation

/// 車両単位で同一 `canonicalMetricKey` の採用元PIDを手動選択した設定値です。
nonisolated public struct CanonicalMetricPreference: Sendable, Equatable, Hashable {
    /// 対象の車両識別子（UUID）です。
    public let vehicleID: UUID
    /// 対象の共通指標キーです。
    public let canonicalMetricKey: String
    /// ユーザーが優先採用するOBD PID要求識別子です。
    public let preferredRequest: OBDPIDRequest
    /// この設定を更新した日時です。
    public let updatedAt: Date

    /// `VehicleID` として扱う補助表現です。
    public var typedVehicleID: VehicleID {
        VehicleID(rawValue: vehicleID)
    }

    /// 手動採用元選択を生成します。
    ///
    /// 責務: 車両・共通指標キー・優先採用PID・更新日時を不変値へ固定します。
    /// - Parameters:
    ///   - vehicleID: 対象の車両UUID。
    ///   - canonicalMetricKey: 共通指標キー文字列（前後空白除去）。
    ///   - preferredRequest: 優先採用するOBD要求識別子。
    ///   - updatedAt: 設定更新日時。
    public init(
        vehicleID: UUID,
        canonicalMetricKey: String,
        preferredRequest: OBDPIDRequest,
        updatedAt: Date
    ) {
        self.vehicleID = vehicleID
        self.canonicalMetricKey = canonicalMetricKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.preferredRequest = preferredRequest
        self.updatedAt = updatedAt
    }

    /// `VehicleID` を指定して手動採用元選択を生成する補助イニシャライザです。
    ///
    /// 責務: `VehicleID` 型を受け取りUUID版イニシャライザへ委譲します。
    /// - Parameters:
    ///   - vehicleID: 対象の車両識別子。
    ///   - canonicalMetricKey: 共通指標キー文字列。
    ///   - preferredRequest: 優先採用するOBD要求識別子。
    ///   - updatedAt: 設定更新日時。
    public init(
        vehicleID: VehicleID,
        canonicalMetricKey: String,
        preferredRequest: OBDPIDRequest,
        updatedAt: Date
    ) {
        self.init(
            vehicleID: vehicleID.rawValue,
            canonicalMetricKey: canonicalMetricKey,
            preferredRequest: preferredRequest,
            updatedAt: updatedAt
        )
    }
}
