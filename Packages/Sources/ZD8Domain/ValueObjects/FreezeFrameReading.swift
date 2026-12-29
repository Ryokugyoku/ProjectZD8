/// Service 02（フリーズフレーム）の 1 PID 分を定義式で数値化した計測値です。
nonisolated public struct FreezeFrameReading: Equatable, Hashable, Codable, Identifiable, Sendable {
    /// 対象の Service/PID 識別子です。
    public let request: OBDPIDRequest
    /// 表示名へ解決するための安定ローカライズキーです。
    public let nameKey: String
    /// 定義式を適用して算出した数値です。
    public let value: Double
    /// 定義に含まれる単位文字列です。
    public let unit: String
    /// 数値化元となった Service 02 の生ペイロードバイト列です。
    public let rawPayload: [UInt8]

    /// 表示要素識別に用いる Service/PID 識別子です。
    public var id: OBDPIDRequest { request }

    /// 数値化済みフリーズフレーム計測値を生成します。
    ///
    /// 責務: 1 件のフリーズフレーム PID の数値・名称キー・単位・生ペイロードを不変値として保持します。
    /// - Parameters:
    ///   - request: 対象の Service/PID 識別子。
    ///   - nameKey: 表示名称のローカライズキー。
    ///   - value: 算出後の数値。
    ///   - unit: 単位文字列。
    ///   - rawPayload: 数値化前の生データバイト列。
    public init(
        request: OBDPIDRequest,
        nameKey: String,
        value: Double,
        unit: String,
        rawPayload: [UInt8]
    ) {
        self.request = request
        self.nameKey = nameKey
        self.value = value
        self.unit = unit
        self.rawPayload = rawPayload
    }
}
