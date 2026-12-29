import Foundation

/// 5系統すべてを網羅した全体および系統別のPID取得カバレッジです。
nonisolated public struct TelemetryObservationCoverage: Codable, Equatable, Sendable {
    /// 固定表示順に並んだ5系統すべてのカバレッジ一覧です（0件の系統も省略しません）。
    public let systemCoverages: [SystemTelemetryCoverage]
    /// 全体で有効数値が1件以上観測されたユニークPID種類数です。
    public let observedPIDCount: Int
    /// 5系統合計の基準期待PID種類数です。
    public let baselineExpectedPIDCount: Int
    /// 全系統で未取得となった基準期待PID要求一覧です。
    public let missingBaselinePIDs: [OBDPIDRequest]
    /// 全系統の有効数値サンプル合計件数です。
    public let totalSampleCount: Int
    /// 非有限値または定義範囲外として除外した全サンプル件数です。
    public let excludedOutOfRangeCount: Int
    /// 全体のカバレッジ充足状態です。
    public let status: CoverageStatus

    /// 5系統分のカバレッジから全体カバレッジを集計します。
    ///
    /// 責務: 全5系統の取得実績と未取得PIDを0埋めせずに統合し、全体の充足状態を算出します。
    /// - Parameter systemCoverages: 各系統のカバレッジ一覧。
    public init(systemCoverages: [SystemTelemetryCoverage]) {
        let sortedCoverages = systemCoverages.sorted { $0.system.displayOrder < $1.system.displayOrder }
        self.systemCoverages = sortedCoverages
        self.observedPIDCount = sortedCoverages.reduce(0) { $0 + $1.observedPIDCount }
        self.baselineExpectedPIDCount = sortedCoverages.reduce(0) { $0 + $1.baselineExpectedPIDCount }
        self.missingBaselinePIDs = sortedCoverages.flatMap(\.missingBaselinePIDs)
        self.totalSampleCount = sortedCoverages.reduce(0) { $0 + $1.totalSampleCount }
        self.excludedOutOfRangeCount = sortedCoverages.reduce(0) { $0 + $1.excludedOutOfRangeCount }
        if observedPIDCount <= 0 || totalSampleCount <= 0 {
            status = .insufficientData
        } else if sortedCoverages.count == TelemetryObservationSystem.allCases.count,
                  sortedCoverages.allSatisfy({ $0.status == .sufficient }) {
            status = .sufficient
        } else {
            status = .partial
        }
    }

    /// 指定した系統のカバレッジを取得します。
    ///
    /// 責務: 対象系統に対応するカバレッジ要素を検索して返します。
    /// - Parameter system: 検索する観察系統。
    /// - Returns: 該当系統のカバレッジ。存在しない場合は `nil`。
    public func coverage(for system: TelemetryObservationSystem) -> SystemTelemetryCoverage? {
        systemCoverages.first { $0.system == system }
    }
}
