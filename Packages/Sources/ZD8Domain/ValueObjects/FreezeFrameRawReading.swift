/// Service 02（フリーズフレーム）の 1 PID 分に対する生応答記録です。
nonisolated public struct FreezeFrameRawReading: Equatable, Hashable, Codable, Sendable {
    /// 要求した標準 OBD-II PID 番号（1 バイト）です。
    public let pid: UInt8
    /// 該当 PID の生応答または失敗分類です。
    public let status: FreezeFrameRawPIDStatus

    /// 1 PID 分のフリーズフレーム生応答記録を生成します。
    ///
    /// 責務: 対象 PID 番号と生応答ステータス（ペイロードまたは失敗種別）を不変値として保持します。
    /// - Parameters:
    ///   - pid: 標準 OBD-II PID 番号。
    ///   - status: 取得した生応答または失敗分類。
    public init(pid: UInt8, status: FreezeFrameRawPIDStatus) {
        self.pid = pid
        self.status = status
    }
}
