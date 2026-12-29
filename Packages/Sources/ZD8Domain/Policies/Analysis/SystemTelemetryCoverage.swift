import Foundation

/// 単一の観察系統におけるPID取得実績と未取得PIDを透明に保持します。
nonisolated public struct SystemTelemetryCoverage: Codable, Equatable, Identifiable, Sendable {
    /// 対象の観察系統です。
    public let system: TelemetryObservationSystem
    /// 有効数値サンプルが1件以上観測されたPID種類数です。
    public let observedPIDCount: Int
    /// 系統で基準として期待する主要PID種類数です。
    public let baselineExpectedPIDCount: Int
    /// 基準期待PIDのうち未取得または有効値ゼロのPID要求一覧です。
    public let missingBaselinePIDs: [OBDPIDRequest]
    /// この系統に属する有効数値サンプルの合計件数です。
    public let totalSampleCount: Int
    /// 非有限値または定義範囲外として除外したサンプル件数です。
    public let excludedOutOfRangeCount: Int
    /// 系統のカバレッジ充足状態です。
    public let status: CoverageStatus

    /// `Identifiable` が使用する系統識別子です。
    public var id: TelemetryObservationSystem { system }

    /// 観測PID種類数・欠損PID・サンプル件数から系統カバレッジを生成します。
    ///
    /// 責務: 取得0件や欠損PIDを隠さず、正確な充足状態付きで1系統のカバレッジを確定します。
    /// - Parameters:
    ///   - system: 対象の観察系統。
    ///   - observedPIDCount: 有効数値が観測されたPID数。
    ///   - baselineExpectedPIDCount: 基準期待PID数。
    ///   - missingBaselinePIDs: 未取得の基準期待PID一覧。
    ///   - totalSampleCount: 有効サンプル合計件数。
    ///   - excludedOutOfRangeCount: 値域外・非有限として除外した件数。
    public init(
        system: TelemetryObservationSystem,
        observedPIDCount: Int,
        baselineExpectedPIDCount: Int,
        missingBaselinePIDs: [OBDPIDRequest],
        totalSampleCount: Int,
        excludedOutOfRangeCount: Int = 0
    ) {
        self.system = system
        self.observedPIDCount = observedPIDCount
        self.baselineExpectedPIDCount = baselineExpectedPIDCount
        self.missingBaselinePIDs = missingBaselinePIDs
        self.totalSampleCount = totalSampleCount
        self.excludedOutOfRangeCount = excludedOutOfRangeCount
        if observedPIDCount <= 0 || totalSampleCount <= 0 {
            status = .insufficientData
        } else if missingBaselinePIDs.isEmpty {
            status = .sufficient
        } else {
            status = .partial
        }
    }
}
