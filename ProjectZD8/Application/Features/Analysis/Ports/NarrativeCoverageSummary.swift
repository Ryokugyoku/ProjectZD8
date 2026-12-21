import Foundation
import ZD8Domain

/// 5 系統別および全体の PID 取得カバレッジを表す、AI 要約入力用の安全サマリーです。
nonisolated struct NarrativeCoverageSummary: Equatable, Sendable {
    /// 単一系統の取得件数と充足状態です。
    nonisolated struct SystemCoverage: Equatable, Sendable {
        /// 対象の観察系統です。
        let system: TelemetryObservationSystem
        /// 有効数値サンプルが観測された PID 種類数です。
        let observedPIDCount: Int
        /// 系統で基準として期待する PID 種類数です。
        let baselineExpectedPIDCount: Int
        /// 系統内の有効サンプル合計件数です。
        let totalSampleCount: Int
        /// 系統のカバレッジ充足状態です。
        let status: CoverageStatus

        /// 系統カバレッジ要約を生成します。
        ///
        /// 責務: 単一系統の取得 PID 数と充足状態を AI 要約入力用へ固定します。
        init(
            system: TelemetryObservationSystem,
            observedPIDCount: Int,
            baselineExpectedPIDCount: Int,
            totalSampleCount: Int,
            status: CoverageStatus
        ) {
            self.system = system
            self.observedPIDCount = observedPIDCount
            self.baselineExpectedPIDCount = baselineExpectedPIDCount
            self.totalSampleCount = totalSampleCount
            self.status = status
        }
    }

    /// 5 系統それぞれのカバレッジ一覧です。
    let systems: [SystemCoverage]
    /// 全体で観測されたユニーク PID 種類数です。
    let observedPIDCount: Int
    /// 全体の基準期待 PID 種類数です。
    let baselineExpectedPIDCount: Int
    /// 全体のカバレッジ充足状態です。
    let overallStatus: CoverageStatus

    /// カバレッジ要約を直接指定して生成します。
    ///
    /// 責務: 5 系統と全体の PID 取得件数・充足状態を AI 要約入力として保持します。
    init(
        systems: [SystemCoverage],
        observedPIDCount: Int,
        baselineExpectedPIDCount: Int,
        overallStatus: CoverageStatus
    ) {
        self.systems = systems
        self.observedPIDCount = observedPIDCount
        self.baselineExpectedPIDCount = baselineExpectedPIDCount
        self.overallStatus = overallStatus
    }

    /// Layer 1 の `TelemetryObservationCoverage` から変換して生成します。
    ///
    /// 責務: ドメインのカバレッジ結果から生 PID 要求配列を除いた要約値を構築します。
    /// - Parameter coverage: ドメイン層で算出した全体カバレッジ。
    init(coverage: TelemetryObservationCoverage) {
        self.systems = coverage.systemCoverages.map { item in
            SystemCoverage(
                system: item.system,
                observedPIDCount: item.observedPIDCount,
                baselineExpectedPIDCount: item.baselineExpectedPIDCount,
                totalSampleCount: item.totalSampleCount,
                status: item.status
            )
        }
        self.observedPIDCount = coverage.observedPIDCount
        self.baselineExpectedPIDCount = coverage.baselineExpectedPIDCount
        self.overallStatus = coverage.status
    }
}
