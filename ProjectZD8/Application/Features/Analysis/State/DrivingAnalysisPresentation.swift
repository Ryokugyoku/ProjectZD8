import Foundation
import ZD8Domain

/// 第 2 層「走行・ドライビング解析（#16）」の iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct DrivingAnalysisPresentation: Equatable, Sendable {
    /// 共通期間・天候フィルタおよび WeatherKit 集計サマリー表示モデルです。
    nonisolated struct WeatherContextSummary: Equatable, Sendable {
        /// 適用中の期間フィルタです。
        let appliedPeriod: AnalysisPeriodFilter
        /// 適用期間フィルタのローカライズキーです。
        let appliedPeriodKey: String
        /// 適用中の共通天候フィルタです。
        let appliedWeatherFilter: AnalysisWeatherFilter
        /// 適用天候フィルタのローカライズキーです。
        let appliedWeatherFilterKey: String
        /// 天候条件に一致したセッション件数です。
        let matchedSessionCount: Int
        /// 期間フィルタ通過後の総スナップショット件数です。
        let totalSnapshotCount: Int
        /// 平均外気温文字列です。
        let averageTemperatureText: String?
        /// 平均相対湿度文字列です。
        let averageHumidityText: String?
        /// 平均気圧文字列です。
        let averagePressureText: String?
        /// 最大風速文字列です。
        let maxWindSpeedText: String?
        /// 最大降水強度文字列です。
        let maxPrecipitationText: String?
        /// 降水観測を含むセッション数です。
        let precipitationSessionCount: Int
        /// 最頻天気 SF Symbols 名です。
        let dominantConditionSymbolName: String?
    }

    /// シビアコンディション 5 観点のうち 1 項目の表示行モデルです。
    nonisolated struct SevereConditionItem: Equatable, Identifiable, Sendable {
        /// シビアコンディション項目種別です。
        nonisolated enum Kind: String, CaseIterable, Sendable {
            /// 短距離走行です。
            case shortTrip
            /// 低速・渋滞走行です。
            case lowSpeed
            /// 高回転・高負荷走行です。
            case highRPMOrLoad
            /// 登坂・山岳走行です。
            case uphillMountain
            /// 悪天候・極端気温走行です。
            case adverseWeatherOrExtremeTemp
        }

        /// `Identifiable` 用種別です。
        let id: Kind
        /// 項目名のローカライズキーです。
        let titleKey: String
        /// 該当比率（0.0...1.0）です。欠損時は `nil`。
        let ratio: Double?
        /// 該当比率の百分率文字列です。
        let percentText: String
        /// 有効データが存在するかを示します。
        let isAvailable: Bool
        /// 補助定量情報（件数・時間・標高等）文字列です。
        let detailText: String?
    }

    /// シビアコンディション項目別定量分解セクションです。
    nonisolated struct SevereConditionSection: Equatable, Sendable {
        /// 有効項目の平均比率（0.0...1.0）です。
        let compositeRatio: Double?
        /// 総合高負荷比率の百分率文字列です。
        let compositePercentText: String
        /// 累積獲得標高文字列です。
        let totalElevationGainText: String
        /// 5 観別の分解行一覧です。
        let items: [SevereConditionItem]
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 理論燃費ウォーターフォールの 1 ステップ表示項目です。
    nonisolated struct WaterfallStep: Equatable, Identifiable, Sendable {
        /// ウォーターフォールの段階種別です。
        nonisolated enum Kind: String, CaseIterable, Sendable {
            /// 平坦・無風・標準大気基準のベース理論燃費です。
            case base
            /// 勾配（登坂位置エネルギー）による差分です。
            case gradeImpact
            /// 気象・空力（向かい風・空気密度）による差分です。
            case weatherAeroImpact
            /// 冷間・アイドリング損失による差分です。
            case coldAndIdleImpact
            /// 実測理論燃費です。
            case actual
        }

        /// `Identifiable` 用種別です。
        let id: Kind
        /// 段階名称のローカライズキーです。
        let titleKey: String
        /// 数値（ベース/実測は km/L 絶対値、負荷項目は km/L 差分）です。
        let valueKmPerL: Double
        /// 整形済み表示文字列（例: `"-1.2 km/L"`）です。
        let formattedValueText: String
        /// 負荷による悪化（負の差分）でないかを示します。
        let isPositiveOrNeutral: Bool
    }

    /// 理論燃費（`MAF × λ`）気象・勾配ウォーターフォールセクションです。
    nonisolated struct FuelWaterfallSection: Equatable, Sendable {
        /// 燃料系 PID（`01/10` MAF または `01/5E` 燃料流量）対応または実測有無による表示可否です。
        let isVisible: Bool
        /// 有効ウォーターフォール算出結果が存在するかを示します。
        let hasData: Bool
        /// ベース理論燃費文字列です。
        let baseTheoreticalText: String?
        /// 実測理論燃費文字列です。
        let actualTheoreticalText: String?
        /// ステップ配列です（データ不在時は空）。
        let steps: [WaterfallStep]
        /// 算出区間総走行距離文字列です。
        let totalDistanceText: String?
        /// 算出区間総消費燃料文字列です。
        let totalFuelText: String?
        /// `λ` 実測 PID を使用したかを示します。
        let usedMeasuredEquivalenceRatio: Bool
        /// 標高データを使用したかを示します。
        let usedElevationData: Bool
        /// 気象データを使用したかを示します。
        let usedWeatherData: Bool
        /// 欠損・仮定条件に関する注記ローカライズキー一覧です。
        let assumptionNoticeKeys: [String]
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 運転スタイルプロファイルセクションです。
    nonisolated struct DrivingStyleSection: Equatable, Sendable {
        /// 急加速回数です。
        let harshAccelerationCount: Int
        /// 急減速回数です。
        let harshBrakingCount: Int
        /// 100 km あたり急加速頻度文字列です。
        let harshAccelerationPer100KmText: String?
        /// 100 km あたり急減速頻度文字列です。
        let harshBrakingPer100KmText: String?
        /// 定速巡航比率（0.0...1.0）です。
        let steadyCruiseRatio: Double?
        /// 定速巡航比率文字列です。
        let steadyCruisePercentText: String
        /// 定速巡航累積時間文字列です。
        let steadyCruiseDurationText: String
        /// 高回転多用度（0.0...1.0）です。
        let highRPMUsageRatio: Double?
        /// 高回転多用度文字列です。
        let highRPMPercentText: String
        /// 走行中平均回転数文字列です。
        let averageDrivingRPMText: String?
        /// 走行中 95 パーセンタイル回転数文字列です。
        let p95DrivingRPMText: String?
        /// 停止アイドリング累積時間文字列です。
        let idleDurationText: String
        /// アイドリング比率（0.0...1.0）です。
        let idleRatio: Double?
        /// アイドリング比率文字列です。
        let idlePercentText: String
        /// 移動区間平均車速文字列です。
        let averageSpeedText: String?
        /// 最高車速文字列です。
        let maximumSpeedText: String?
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 交通規制横断集計セクションです。
    nonisolated struct RoadRegulationSection: Equatable, Sendable {
        /// 有効な交通規制データセットが取り込まれているかを示します。
        let hasActiveDatasets: Bool
        /// 照合完了セッション数です。
        let evaluatedSessionCount: Int
        /// `.removed` により車速不在で除外されたセッション数です。
        let excludedRemovedSessionCount: Int
        /// `.removed` 除外がある場合の透明注記ローカライズキーです。
        let excludedRemovedNoticeKey: String?
        /// 軌跡なしセッション数です。
        let noTrackSessionCount: Int
        /// 規制データ範囲外セッション数です。
        let noRegulationDataSessionCount: Int
        /// 制限速度順守率（0.0...1.0）です。
        let speedLimitComplianceRate: Double?
        /// 制限速度順守率の百分率文字列です。
        let speedLimitComplianceText: String
        /// 制限速度適合件数です。
        let speedLimitCompliantCount: Int
        /// 制限速度超過件数です。
        let speedLimitExceededCount: Int
        /// 制限速度判定総数です。
        let speedLimitTotalCount: Int
        /// 一時停止順守率（0.0...1.0）です。
        let stopComplianceRate: Double?
        /// 一時停止順守率の百分率文字列です。
        let stopComplianceText: String
        /// 一時停止停止件数です。
        let stopCompliantCount: Int
        /// 一時停止未停止件数です。
        let stopNotStoppedCount: Int
        /// 一時停止判定総数です。
        let stopTotalCount: Int
        /// 一方通行順行件数です。
        let oneWayCompliantCount: Int
        /// 一方通行逆走確認件数です。
        let oneWayPossibleIssueCount: Int
        /// 一方通行判定総数です。
        let oneWayTotalCount: Int
        /// 徐行区間判定総数です。
        let slowDownTotalCount: Int
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 対象セッション件数です。
    let sessionCount: Int
    /// 総走行距離文字列です。
    let totalDistanceText: String
    /// 総走行時間文字列です。
    let totalDurationText: String
    /// 共通天候フィルタ・環境サマリー表示です。
    let weatherContext: WeatherContextSummary
    /// シビアコンディション定量分解セクションです。
    let severeConditionSection: SevereConditionSection
    /// 理論燃費ウォーターフォールセクションです。
    let fuelWaterfallSection: FuelWaterfallSection
    /// 運転スタイルセクションです。
    let drivingStyleSection: DrivingStyleSection
    /// 交通規制横断集計セクションです。
    let roadRegulationSection: RoadRegulationSection

    /// `AnalysisWorkspaceSnapshot` から走行・ドライビング詳細表示データを構築します。
    ///
    /// 責務: シビアコンディション・理論燃費ウォーターフォール・運転スタイル・交通規制横断集計・天候サマリーを一貫生成します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> DrivingAnalysisPresentation {
        let driving = snapshot.drivingBehavior
        let defs = snapshot.resolvedDefinitions
        return DrivingAnalysisPresentation(
            sessionCount: driving.sessionCount,
            totalDistanceText: AnalysisMetricFormatter.unitTextOrDash(driving.totalDistanceKilometers, unit: "km"),
            totalDurationText: AnalysisMetricFormatter.durationText(driving.totalDurationSeconds),
            weatherContext: buildWeatherContext(
                filter: snapshot.appliedFilter,
                environment: snapshot.environmentAggregate
            ),
            severeConditionSection: buildSevereConditionSection(driving.severeConditionBreakdown, definitions: defs),
            fuelWaterfallSection: buildFuelWaterfallSection(driving.fuelEconomyWaterfall, snapshot: snapshot),
            drivingStyleSection: buildDrivingStyleSection(driving.drivingStyle, definitions: defs),
            roadRegulationSection: buildRoadRegulationSection(snapshot.roadRegulationSummary, definitions: defs)
        )
    }
}
