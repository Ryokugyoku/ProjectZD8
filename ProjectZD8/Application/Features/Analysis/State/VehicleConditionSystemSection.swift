import Foundation
import ZD8Domain

/// 動的 5 系統の折りたたみ用行モデル（主要指標最大 3 項目＋その他取得済み PID 一覧＋未取得透明表示）です。
nonisolated struct VehicleConditionSystemSection: Equatable, Identifiable, Sendable {
    /// 未取得の基準 PID を透明に表示するための項目です。
    nonisolated struct MissingPID: Equatable, Identifiable, Sendable {
        /// PID 要求識別子です。
        let request: OBDPIDRequest
        /// PID 名称のローカライズキーです。
        let nameKey: String

        /// `Identifiable` が使用する PID 識別子です。
        var id: OBDPIDRequest { request }
    }

    /// 系統内の 1 PID 指標を表す折りたたみ行モデルです。
    nonisolated struct MetricRow: Equatable, Identifiable, Sendable {
        /// PID 要求識別子です。
        let request: OBDPIDRequest
        /// 表示名のローカライズキーです。
        let nameKey: String
        /// 数値の単位です。
        let unit: String
        /// 主要指標（上位最大 3 件）として常時表示対象かを示します。
        let isPrimary: Bool
        /// 有効値が得られたセッション数です。
        let observedSessionCount: Int
        /// 全有効セッションの合計サンプル数です。
        let totalSampleCount: Int
        /// 各セッション中央値群の統合中央値です。
        let accumulatedMedian: Double
        /// 各セッション p95 群の統合参考値です。
        let accumulatedP95: Double
        /// 全セッションを通じた最小値です。
        let minimumValue: Double
        /// 全セッションを通じた最大値です。
        let maximumValue: Double
        /// 最新有効セッションの中央値です。
        let latestSessionMedian: Double?
        /// 過去参照群に対するロバスト乖離度です。比較不能時は `nil` です。
        let robustDeviation: Double?
        /// 比較状態（`.compared` / `.insufficientData`）です。
        let comparisonStatus: VehicleTelemetryTrendComparison.Status
        /// 乖離の継続性区分です。
        let persistence: VehicleTelemetryTrendComparison.Persistence
        /// 指標単位の乖離方向キーです。
        let directionKey: String
        /// 継続性区分のローカライズキーです。
        let persistenceKey: String

        /// `Identifiable` が使用する PID 識別子です。
        var id: OBDPIDRequest { request }
    }

    /// 対象の観察系統です。
    let system: TelemetryObservationSystem
    /// 系統見出しのローカライズキーです。
    let titleKey: String
    /// 系統説明のローカライズキーです。
    let summaryKey: String
    /// 系統を表す SF Symbol 名です。
    let symbolName: String
    /// 系統のカバレッジ充足状態です。
    let coverageStatus: CoverageStatus
    /// カバレッジ状態のローカライズキーです。
    let coverageStatusKey: String
    /// 有効観測された PID 種類数です。
    let observedPIDCount: Int
    /// 基準期待 PID 種類数です。
    let baselineExpectedPIDCount: Int
    /// 値域外・非有限として除外されたサンプル数です。
    let excludedOutOfRangeCount: Int
    /// 未取得の基準期待 PID 一覧です。
    let missingBaselinePIDs: [MissingPID]
    /// 系統の過去比較状態です。
    let trendStatus: VehicleTelemetryTrendComparison.Status
    /// 系統の主な乖離方向です。
    let dominantDirection: VehicleTelemetryTrendComparison.DeviationDirection
    /// 系統の乖離継続性です。
    let persistence: VehicleTelemetryTrendComparison.Persistence
    /// 系統内で最大の絶対乖離度です。
    let maxAbsoluteDeviation: Double?
    /// 系統ヘッダーへ表示する傾向バッジのローカライズキーです。
    let trendBadgeKey: String
    /// 主要指標（最大 3 件）の行一覧です。
    let primaryRows: [MetricRow]
    /// `DisclosureGroup` 展開対象のその他取得済み PID 行一覧です。
    let secondaryRows: [MetricRow]
    /// 取得 PID が 0 件の場合に表示する透明メッセージキーです。
    let emptyMessageKey: String?

    /// `Identifiable` が使用する系統識別子です。
    var id: TelemetryObservationSystem { system }
    /// 折りたたみ展開対象のその他指標が存在するかを示します。
    var hasSecondaryRows: Bool { !secondaryRows.isEmpty }

    /// `VehiclePerformanceProfile` から表示順固定の 5 系統セクション一覧を構築します。
    ///
    /// 責務: 取得 0 件系統や未取得基準 PID を隠さず、主要指標＋展開用その他指標へ整形します。
    /// - Parameter profile: 統合済みの車両総括プロファイル。
    /// - Returns: 表示順（`displayOrder`）で並んだ 5 系統セクション一覧。
    static func buildAll(from profile: VehiclePerformanceProfile) -> [VehicleConditionSystemSection] {
        profile.systemProfiles
            .sorted { $0.system.displayOrder < $1.system.displayOrder }
            .map(buildSection(from:))
    }

    /// 観察系統に対応する SF Symbol 名を返します。
    ///
    /// 責務: iOS / macOS 共通で一貫した系統アイコン名を返します。
    static func symbolName(for system: TelemetryObservationSystem) -> String {
        switch system {
        case .thermalManagement: "thermometer.medium"
        case .intakeCombustionIgnition: "wind"
        case .drivetrainLoadThrottle: "gauge.with.dots.needle.67percent"
        case .powerAndEnvironment: "bolt.12"
        case .diagnosticsAndRuntime: "wrench.and.screwdriver"
        }
    }

    /// 1 系統のプロファイルから画面セクションモデルを構築します。
    ///
    /// 責務: カバレッジ・未取得基準 PID・傾向バッジ・主要/その他指標行を 1 系統分へ集約します。
    private static func buildSection(
        from systemProfile: VehiclePerformanceProfile.SystemProfile
    ) -> VehicleConditionSystemSection {
        let system = systemProfile.system
        let coverage = systemProfile.coverage
        let trend = systemProfile.trendComparison
        let primaryRows = systemProfile.primaryMetrics.map(makeMetricRow(from:))
        let secondaryRows = systemProfile.secondaryMetrics.map(makeMetricRow(from:))
        let missingPIDs = coverage.missingBaselinePIDs.map { request in
            MissingPID(
                request: request,
                nameKey: String(format: "obd.pid.%02X.%02X.name", request.service, request.pid)
            )
        }
        let emptyMessageKey = (primaryRows.isEmpty && secondaryRows.isEmpty)
            ? "analysis.condition.system.empty_observed"
            : nil

        return VehicleConditionSystemSection(
            system: system,
            titleKey: system.titleKey,
            summaryKey: system.summaryKey,
            symbolName: symbolName(for: system),
            coverageStatus: coverage.status,
            coverageStatusKey: coverage.status.localizationKey,
            observedPIDCount: coverage.observedPIDCount,
            baselineExpectedPIDCount: coverage.baselineExpectedPIDCount,
            excludedOutOfRangeCount: coverage.excludedOutOfRangeCount,
            missingBaselinePIDs: missingPIDs,
            trendStatus: trend.status,
            dominantDirection: trend.dominantDirection,
            persistence: trend.persistence,
            maxAbsoluteDeviation: trend.maxAbsoluteDeviation,
            trendBadgeKey: trendBadgeKey(for: trend),
            primaryRows: primaryRows,
            secondaryRows: secondaryRows,
            emptyMessageKey: emptyMessageKey
        )
    }

    /// 蓄積指標サマリーから折りたたみ行モデルを構築します。
    ///
    /// 責務: 統計値と乖離・継続性キーを行単位の純粋表示モデルへ変換します。
    private static func makeMetricRow(
        from metric: VehiclePerformanceProfile.AccumulatedMetricSummary
    ) -> MetricRow {
        let comparisonStatus = metric.trendComparison?.status ?? .insufficientData
        let persistence = metric.trendComparison?.persistence ?? .insufficientData
        let deviation = metric.trendComparison?.robustDeviation
        return MetricRow(
            request: metric.request,
            nameKey: metric.nameKey,
            unit: metric.unit,
            isPrimary: metric.isPrimary,
            observedSessionCount: metric.observedSessionCount,
            totalSampleCount: metric.totalSampleCount,
            accumulatedMedian: metric.accumulatedMedian,
            accumulatedP95: metric.accumulatedP95,
            minimumValue: metric.minimumValue,
            maximumValue: metric.maximumValue,
            latestSessionMedian: metric.latestSessionMedian,
            robustDeviation: deviation,
            comparisonStatus: comparisonStatus,
            persistence: persistence,
            directionKey: metricDirectionKey(status: comparisonStatus, deviation: deviation),
            persistenceKey: persistenceLocalizationKey(for: persistence)
        )
    }

    /// 系統比較結果に対応する傾向バッジキーを返します。
    ///
    /// 責務: `.insufficientData` と各乖離方向を対応するローカライズキーへ写像します。
    private static func trendBadgeKey(
        for comparison: VehicleTelemetryTrendComparison.SystemComparison
    ) -> String {
        guard comparison.status == .compared else {
            return "analysis.condition.trend.status.insufficient_data"
        }
        return "analysis.condition.trend.direction.\(comparison.dominantDirection.rawValue)"
    }

    /// 指標単位の乖離方向ローカライズキーを返します。
    ///
    /// 責務: 符号付き乖離度と比較状態から表示用の方向キーを決定します。
    private static func metricDirectionKey(
        status: VehicleTelemetryTrendComparison.Status,
        deviation: Double?
    ) -> String {
        guard status == .compared, let deviation, deviation.isFinite else {
            return "analysis.condition.trend.direction.insufficientData"
        }
        if abs(deviation) < 1.5 {
            return "analysis.condition.trend.direction.neutral"
        }
        return deviation > 0
            ? "analysis.condition.trend.direction.higher"
            : "analysis.condition.trend.direction.lower"
    }

    /// 継続性区分に対応するローカライズキーを返します。
    ///
    /// 責務: `Persistence` 列挙値を表示キーへ写像します。
    static func persistenceLocalizationKey(
        for persistence: VehicleTelemetryTrendComparison.Persistence
    ) -> String {
        "analysis.condition.persistence.\(persistence.rawValue)"
    }
}
