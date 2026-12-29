import Foundation

/// 単一セッションの決定論的観察へ投入する1件のPID観測入力です。
nonisolated public struct SessionTelemetrySampleInput: Codable, Equatable, Sendable {
    /// セッション内の記録順序です。
    public let sequence: Int64
    /// 応答を観測した実時刻です。
    public let observedAt: Date
    /// OBD ServiceとPIDの要求識別子です。
    public let request: OBDPIDRequest
    /// 表示名へ解決する安定キーです。
    public let nameKey: String?
    /// 数式変換後の数値です。未デコードまたは欠測時は `nil` です。
    public let value: Double?
    /// 数値の単位です。
    public let unit: String?
    /// 車種専用PIDの場合の適用型式コードです。
    public let vehicleModelCode: String?
    /// PID定義に基づく許容最小値です。制限なしの場合は `nil` です。
    public let minimumValue: Double?
    /// PID定義に基づく許容最大値です。制限なしの場合は `nil` です。
    public let maximumValue: Double?
    /// 同義指標を解決するための共通指標キーです。未指定時は `nil` です。
    public let canonicalMetricKey: String?
    /// 定義の校正・検証状態です。既定は `.verified` です。
    public let verificationStatus: OBDPIDVerificationStatus
    /// PID定義の由来（データ元）区分です。既定は `.officialAdmin` です。
    public let originKind: OBDPIDOriginKind
    /// PID定義が数式変換可能な状態であったかを示します。
    public let isDecodable: Bool

    /// 定義が検証済みかつ端末独自定義（`.localCustom`）でないかを返します。
    public var isVerifiedOfficialOrCommunity: Bool {
        verificationStatus == .verified && originKind != .localCustom
    }

    /// 1件のPID観測入力を生成します。
    ///
    /// 責務: 生タイムライン行の数値・時刻・定義値域を不変な観察入力値へ固定します。
    /// - Parameters:
    ///   - sequence: セッション内の記録順序。
    ///   - observedAt: 応答観測時刻。
    ///   - request: OBD Service/PID要求識別子。
    ///   - nameKey: PID名称のローカライズキー。
    ///   - value: デコード済み数値。
    ///   - unit: 数値の単位。
    ///   - vehicleModelCode: 車種専用PIDの型式コード。
    ///   - minimumValue: 定義上の許容最小値。
    ///   - maximumValue: 定義上の許容最大値。
    ///   - canonicalMetricKey: 共通指標キー（任意）。
    ///   - verificationStatus: 校正・検証状態（既定は `.verified`）。
    ///   - isDecodable: 数式評価可能な定義か。
    ///   - originKind: PID定義の由来区分（既定は `.officialAdmin`）。
    public init(
        sequence: Int64,
        observedAt: Date,
        request: OBDPIDRequest,
        nameKey: String? = nil,
        value: Double?,
        unit: String? = nil,
        vehicleModelCode: String? = nil,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        canonicalMetricKey: String? = nil,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDecodable: Bool = true,
        originKind: OBDPIDOriginKind = .officialAdmin
    ) {
        self.sequence = sequence
        self.observedAt = observedAt
        self.request = request
        self.nameKey = nameKey
        self.value = value
        self.unit = unit
        self.vehicleModelCode = vehicleModelCode
        self.minimumValue = minimumValue
        self.maximumValue = maximumValue
        self.canonicalMetricKey = canonicalMetricKey
        self.verificationStatus = verificationStatus
        self.originKind = originKind
        self.isDecodable = isDecodable
    }
}
