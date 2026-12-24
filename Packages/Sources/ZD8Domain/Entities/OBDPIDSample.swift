import Foundation

/// 検証済み定義で数値化した1件のOBD PID観測です。
nonisolated public struct OBDPIDSample: Equatable, Identifiable, Sendable {
    /// Service/PIDの複合識別子です。
    public let request: OBDPIDRequest
    /// 表示名へ解決できる安定キーです。
    public let nameKey: String
    /// 定義式を適用した数値です。
    public let value: Double
    /// 定義に含まれる単位です。
    public let unit: String
    /// 車種専用PIDの場合に表示する型式です。
    public let vehicleModelCode: String?
    /// 同義指標を解決するための共通指標キーです。
    public let canonicalMetricKey: String?
    /// 3段解決により確定した5系統カテゴリです。未設定時は `nil` です。
    public let category: OBDPIDCategory?
    /// 定義の校正・検証状態です。
    public let verificationStatus: OBDPIDVerificationStatus
    /// 未校正定義確認用の生応答バイト列です。通常（`.verified`）時はメモリ負荷抑制のため `nil` です。
    public let rawPayload: [UInt8]?
    /// 観測完了日時です。
    public let observedAt: Date
    /// 項目概要のローカライズキーです。
    public let summaryKey: String
    /// 高値時説明のローカライズキーです。
    public let highValueKey: String
    /// 低値時説明のローカライズキーです。
    public let lowValueKey: String
    /// 相関項目説明のローカライズキーです。
    public let correlationKey: String

    /// SwiftUI表示で使用するService/PID識別子です。
    public var id: OBDPIDRequest { request }

    /// 数値化済みPID観測を生成します。
    ///
    /// 責務: 1件のService/PID数値を名称、単位、観測日時と同じ不変値へ固定します。
    /// - Parameters:
    ///   - request: Service/PIDの複合識別子。
    ///   - nameKey: ローカライズ用名称キー。
    ///   - value: 定義式適用後の数値。
    ///   - unit: 数値の単位。
    ///   - vehicleModelCode: 車種専用PIDの適用型式。
    ///   - canonicalMetricKey: 同義指標統合用の共通キー。
    ///   - category: 解決済み5系統カテゴリ。
    ///   - verificationStatus: 校正・検証状態（既定は `.verified`）。
    ///   - rawPayload: 実験的定義確認用の生バイト列（既定は `nil`）。
    ///   - observedAt: 観測完了日時。
    ///   - summaryKey: 項目概要のローカライズキー。
    ///   - highValueKey: 高値時説明のローカライズキー。
    ///   - lowValueKey: 低値時説明のローカライズキー。
    ///   - correlationKey: 相関項目説明のローカライズキー。
    public init(
        request: OBDPIDRequest,
        nameKey: String,
        value: Double,
        unit: String,
        vehicleModelCode: String? = nil,
        canonicalMetricKey: String? = nil,
        category: OBDPIDCategory? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        rawPayload: [UInt8]? = nil,
        observedAt: Date,
        summaryKey: String = "obd.pid.help.unconfirmed.summary",
        highValueKey: String = "obd.pid.help.unconfirmed.high",
        lowValueKey: String = "obd.pid.help.unconfirmed.low",
        correlationKey: String = "obd.pid.help.unconfirmed.correlation"
    ) {
        self.request = request
        self.nameKey = nameKey
        self.value = value
        self.unit = unit
        self.vehicleModelCode = vehicleModelCode
        self.canonicalMetricKey = canonicalMetricKey
        self.category = category
        self.verificationStatus = verificationStatus
        self.rawPayload = rawPayload
        self.observedAt = observedAt
        self.summaryKey = summaryKey
        self.highValueKey = highValueKey
        self.lowValueKey = lowValueKey
        self.correlationKey = correlationKey
    }
}
