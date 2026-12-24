import Foundation

/// 車両別拡張PIDプローブの確定結果種別です。
nonisolated public enum VehiclePIDProbeOutcomeKind: String, Equatable, Hashable, Codable, Sendable, CaseIterable {
    /// 実車から正応答を受信しました。
    case supported
    /// UDS NRC `0x11`（サービス非対応）を受信しました。
    case unsupportedNRC11
    /// UDS NRC `0x31`（要求DID非対応）を受信しました。
    case unsupportedNRC31
    /// 同セッション内で他応答を確認した上で `NO DATA` となりました。
    case noData
}

/// 車両とPID候補ごとの確定プローブ結果です。
nonisolated public struct VehiclePIDProbeOutcome: Equatable, Hashable, Sendable {
    /// 対象のアプリ内車両識別子です。
    public let vehicleID: VehicleID
    /// 対象のService/PID/ヘッダー要求です。
    public let request: OBDPIDRequest
    /// 確定したプローブ結果種別です。
    public let outcomeKind: VehiclePIDProbeOutcomeKind
    /// この結果を確定したマスタ改訂番号です。
    public let probedRevision: Int
    /// この結果を確定した日時です。
    public let probedAt: Date

    /// 車両別プローブ確定結果を生成します。
    ///
    /// 責務: 1件の車両×PID候補に対する確定プローブ判定と改訂番号・日時を固定します。
    /// - Parameters:
    ///   - vehicleID: 対象の車両識別子。
    ///   - request: 対象のService/PID/ヘッダー要求。
    ///   - outcomeKind: 確定した結果種別。
    ///   - probedRevision: 確定時のマスタ改訂番号。
    ///   - probedAt: 確定日時。
    public init(
        vehicleID: VehicleID,
        request: OBDPIDRequest,
        outcomeKind: VehiclePIDProbeOutcomeKind,
        probedRevision: Int,
        probedAt: Date
    ) {
        self.vehicleID = vehicleID
        self.request = request
        self.outcomeKind = outcomeKind
        self.probedRevision = probedRevision
        self.probedAt = probedAt
    }

    /// 継続収集可能な正応答対応済みかどうかです。
    public var isSupported: Bool {
        outcomeKind == .supported
    }
}

/// 車両単位の拡張PID初回プローブ完了状態です。
nonisolated public struct VehiclePIDProbeState: Equatable, Sendable {
    /// 対象のアプリ内車両識別子です。
    public let vehicleID: VehicleID
    /// 前回プローブ時に使用した正規化車両型式コードです。
    public let vehicleModelCode: String?
    /// 前回プローブで確定済みのマスタ最大改訂番号です。
    public let probedMasterRevision: Int
    /// 前回プローブ時に使用した車両モデル年です。
    public let modelYear: Int?
    /// 前回プローブを実施した日時です。
    public let probedAt: Date

    /// 車両単位の拡張PIDプローブ状態を生成します。
    ///
    /// 責務: 再プローブ要否判定に使用する型式・年式・改訂番号のスナップショットを固定します。
    /// - Parameters:
    ///   - vehicleID: 対象の車両識別子。
    ///   - vehicleModelCode: プローブ時の正規化車両型式コード。
    ///   - probedMasterRevision: 確定済みのマスタ改訂番号（0以上）。
    ///   - modelYear: プローブ時の車両モデル年。
    ///   - probedAt: プローブ完了日時。
    public init(
        vehicleID: VehicleID,
        vehicleModelCode: String?,
        probedMasterRevision: Int,
        modelYear: Int?,
        probedAt: Date
    ) {
        self.vehicleID = vehicleID
        self.vehicleModelCode = vehicleModelCode
        self.probedMasterRevision = max(0, probedMasterRevision)
        self.modelYear = modelYear
        self.probedAt = probedAt
    }
}
