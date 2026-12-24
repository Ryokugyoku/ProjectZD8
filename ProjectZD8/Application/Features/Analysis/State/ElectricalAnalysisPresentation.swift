import Foundation
import ZD8Domain

/// 第 2 層「電装・ヘルス解析（#17）」の iOS / macOS 共通表示データを構築する純粋プレゼンテーションモデルです。
nonisolated struct ElectricalAnalysisPresentation: Equatable, Sendable {
    /// セッション単位の ECU 電圧 3 ラインおよび外気温データ点です。
    nonisolated struct SessionVoltagePoint: Equatable, Identifiable, Sendable {
        /// セッション識別子です。
        let id: ConnectionSessionID
        /// セッション開始日時です。
        let startedAt: Date
        /// 外気温の整形文字列です（未取得時は `nil`）。
        let ambientTemperatureText: String?
        /// 外気温帯区分です。
        let temperatureBand: ElectricalAmbientTemperatureBand?
        /// 始動・クランキング最低電圧（V）です。
        let startingMinimumVoltageVolts: Double?
        /// アイドリング平均電圧（V）です。
        let idleAverageVoltageVolts: Double?
        /// 走行・充電平均電圧（V）です。
        let drivingAverageVoltageVolts: Double?
        /// 走行・充電最大電圧（V）です。
        let drivingMaximumVoltageVolts: Double?
        /// クランキング回転数条件で始動電圧を抽出したかを示します。
        let usedCrankingRPMWindow: Bool
    }

    /// 外気温帯別の始動最低電圧・充電電圧サマリー行です。
    nonisolated struct TemperatureBandRow: Equatable, Identifiable, Sendable {
        /// 外気温帯区分です。
        let id: ElectricalAmbientTemperatureBand
        /// 温度帯名のローカライズキーです。
        let bandTitleKey: String
        /// 当該温度帯の有効セッション件数です。
        let sessionCount: Int
        /// 始動最低電圧の最小値文字列です。
        let minimumStartingText: String?
        /// 始動最低電圧の平均値文字列です。
        let averageStartingText: String?
        /// 最新セッションの始動最低電圧文字列です。
        let latestStartingText: String?
        /// 走行時平均充電電圧文字列です。
        let averageDrivingText: String?
    }

    /// ECU 電圧 3 ライン × 外気温トレンドセクションです。
    nonisolated struct VoltageTrendSection: Equatable, Sendable {
        /// `01/42` 対応または電圧サンプル存在時のみ `true` です。
        let isVisible: Bool
        /// 有効な ECU 電圧サンプルが存在するかを示します。
        let hasData: Bool
        /// 電装系観察安定指標（0...100）です。
        let observationStabilityScore: Double?
        /// 整形済み観察安定指標文字列です。
        let formattedStabilityScore: String
        /// 全期間始動最低電圧の最小値文字列です。
        let overallStartingMinText: String?
        /// 全期間始動最低電圧の平均値文字列です。
        let overallStartingAvgText: String?
        /// 最新セッション始動最低電圧文字列です。
        let latestStartingMinText: String?
        /// 全期間アイドリング平均電圧文字列です。
        let overallIdleAvgText: String?
        /// 全期間走行平均電圧文字列です。
        let overallDrivingAvgText: String?
        /// 全期間走行最大電圧文字列です。
        let overallDrivingMaxText: String?
        /// 時系列昇順の 3 ライン電圧推移点です。
        let sessionPoints: [SessionVoltagePoint]
        /// 外気温帯別の集計行一覧です。
        let temperatureBandRows: [TemperatureBandRow]
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// バッテリー側 vs オルタネーター側 傾向切り分けセクションです。
    nonisolated struct SourceIsolationSection: Equatable, Sendable {
        /// `01/42` 対応または電圧サンプル存在時のみ `true` です。
        let isVisible: Bool
        /// バッテリー側観察ステータスです。
        let batteryStatus: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus
        /// バッテリー側ステータスのローカライズキーです。
        let batteryStatusKey: String
        /// バッテリー側客観要約のローカライズキーです。
        let batterySummaryKey: String
        /// 始動最低電圧が目安未満だったセッション数です。
        let lowStartingVoltageSessionCount: Int
        /// オルタネーター側観察ステータスです。
        let alternatorStatus: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus
        /// オルタネーター側ステータスのローカライズキーです。
        let alternatorStatusKey: String
        /// オルタネーター側客観要約のローカライズキーです。
        let alternatorSummaryKey: String
        /// 走行充電電圧が低位域だったセッション数です。
        let lowChargingVoltageSessionCount: Int
        /// 走行充電電圧が高位域だったセッション数です。
        let highChargingVoltageSessionCount: Int
        /// 充電電圧変動幅拡大傾向が観測されたかを示します。
        let isChargingVoltageUnstableObserved: Bool
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 充電収支バランスセクションです。
    nonisolated struct ChargingBalanceSection: Equatable, Sendable {
        /// `01/42` 対応または電圧サンプル存在時のみ `true` です。
        let isVisible: Bool
        /// 充電収支バランスステータスです。
        let status: ElectricalHealthAnalysisResult.ChargingBalanceSummary.BalanceStatus
        /// 充電収支バランスステータスのローカライズキーです。
        let statusKey: String
        /// 充電収支バランス指標（0...100）です。
        let balanceScore: Double?
        /// 整形済み充電収支バランス指標文字列です。
        let formattedBalanceScore: String
        /// 短距離評価トリップ件数です。
        let evaluatedTripCount: Int
        /// 短距離走行該当件数です。
        let shortTripCount: Int
        /// 短距離走行比率の百分率文字列です。
        let shortTripPercentText: String
        /// 適正充電電圧帯滞在時間文字列です。
        let adequateChargingDurationText: String
        /// 合計計測時間文字列です。
        let totalObservedDurationText: String
        /// 適正充電電圧帯滞在比率の百分率文字列です。
        let adequateChargingPercentText: String
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// MIL 点灯距離（`01/21`）・DTC 消去後距離（`01/31`）履歴の 1 行です。
    nonisolated struct DiagnosticEntry: Equatable, Identifiable, Sendable {
        /// セッション識別子です。
        let id: ConnectionSessionID
        /// セッション開始日時です。
        let startedAt: Date
        /// MIL 点灯距離文字列です（未取得時は `"--"`）。
        let milOnDistanceText: String
        /// DTC 消去後距離文字列です（未取得時は `"--"`）。
        let sinceCodesClearedText: String
    }

    /// MIL 点灯／消去距離（取得範囲内）セクションです。
    nonisolated struct DiagnosticDistanceSection: Equatable, Sendable {
        /// `01/21` または `01/31` の対応・実測時のみ `true` です。
        let isVisible: Bool
        /// 取得範囲内での最新 MIL 点灯距離文字列です（未取得時は `"--"`、0 埋めしません）。
        let latestMILOnDistanceText: String
        /// 取得範囲内での最大 MIL 点灯距離文字列です。
        let maximumMILOnDistanceText: String?
        /// 取得範囲内での最新 DTC 消去後距離文字列です（未取得時は `"--"`）。
        let latestClearedDistanceText: String
        /// 正の MIL 点灯距離（> 0 km）が観測されたかを示します。
        let hasPositiveMILOnDistance: Bool
        /// 観測状態を表すローカライズキーです。
        let statusKey: String
        /// セッションごとの距離履歴一覧です。
        let entries: [DiagnosticEntry]
        /// 算出根拠 `ⓘ` インスペクターです。
        let inspector: AnalysisCalculationInspectorPresentation
    }

    /// 解析対象セッション件数です。
    let analyzedSessionCount: Int
    /// 有効 ECU 電圧サンプル合計数です。
    let totalValidVoltageSampleCount: Int
    /// ECU 電圧 3 ライン × 外気温トレンドセクションです。
    let voltageTrendSection: VoltageTrendSection
    /// バッテリー側 vs オルタネーター側切り分けセクションです。
    let sourceIsolationSection: SourceIsolationSection
    /// 充電収支バランスセクションです。
    let chargingBalanceSection: ChargingBalanceSection
    /// MIL 点灯／消去距離履歴セクションです。
    let diagnosticDistanceSection: DiagnosticDistanceSection
    /// 電装系に厳密分離された整備ケア・履歴セクションです。
    let maintenanceSection: AnalysisMaintenanceCarePresentation.DomainSection
    /// いずれかのテレメトリカードが表示可能かを示します。
    var hasAnyVisibleTelemetrySection: Bool {
        voltageTrendSection.isVisible || diagnosticDistanceSection.isVisible
    }

    /// `AnalysisWorkspaceSnapshot` から電装・ヘルス詳細表示データを構築します。
    ///
    /// 責務: Capability 駆動表示判定・3 ライン×外気温・バッテリー/オルタ切り分け・充電収支・MIL 記録・電装整備分離を生成します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> ElectricalAnalysisPresentation {
        let electrical = snapshot.electricalHealth
        let supportsVoltage = electrical.totalValidVoltageSampleCount > 0
            || snapshot.supportsPID(service: 0x01, pid: 0x42)
        let supportsDiagnostic = !electrical.diagnosticDistanceHistory.entries.isEmpty
            || snapshot.supportsPID(service: 0x01, pid: 0x21)
            || snapshot.supportsPID(service: 0x01, pid: 0x31)

        let defs = snapshot.resolvedDefinitions
        return ElectricalAnalysisPresentation(
            analyzedSessionCount: electrical.analyzedSessionCount,
            totalValidVoltageSampleCount: electrical.totalValidVoltageSampleCount,
            voltageTrendSection: buildVoltageTrendSection(electrical, isVisible: supportsVoltage, definitions: defs),
            sourceIsolationSection: buildSourceIsolationSection(electrical, isVisible: supportsVoltage, definitions: defs),
            chargingBalanceSection: buildChargingBalanceSection(electrical, isVisible: supportsVoltage, definitions: defs),
            diagnosticDistanceSection: buildDiagnosticSection(electrical, isVisible: supportsDiagnostic, definitions: defs),
            maintenanceSection: AnalysisMaintenanceCarePresentation.domainSection(
                for: .electrical,
                from: snapshot.maintenanceSummary
            )
        )
    }

    /// ECU 電圧 3 ライン × 外気温トレンドセクションを構築します。
    ///
    /// 責務: セッション別電圧点・温度帯別サマリー・全体統計を整形します。
    private static func buildVoltageTrendSection(
        _ electrical: ElectricalHealthAnalysisResult,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> VoltageTrendSection {
        let points = electrical.sessionTrends.map { trend in
            SessionVoltagePoint(
                id: trend.sessionID,
                startedAt: trend.startedAt,
                ambientTemperatureText: AnalysisMetricFormatter.optionalUnitText(trend.ambientTemperatureCelsius, unit: "°C"),
                temperatureBand: trend.temperatureBand,
                startingMinimumVoltageVolts: trend.startingMinimumVoltageVolts,
                idleAverageVoltageVolts: trend.idleAverageVoltageVolts,
                drivingAverageVoltageVolts: trend.drivingAverageVoltageVolts,
                drivingMaximumVoltageVolts: trend.drivingMaximumVoltageVolts,
                usedCrankingRPMWindow: trend.usedCrankingRPMWindow
            )
        }
        let bands = electrical.temperatureBandSummaries.map { summary in
            TemperatureBandRow(
                id: summary.band,
                bandTitleKey: summary.band.localizationKey,
                sessionCount: summary.sessionCount,
                minimumStartingText: AnalysisMetricFormatter.optionalUnitText(summary.minimumStartingVoltageVolts, unit: "V", fractionDigits: 2),
                averageStartingText: AnalysisMetricFormatter.optionalUnitText(summary.averageStartingVoltageVolts, unit: "V", fractionDigits: 2),
                latestStartingText: AnalysisMetricFormatter.optionalUnitText(summary.latestStartingVoltageVolts, unit: "V", fractionDigits: 2),
                averageDrivingText: AnalysisMetricFormatter.optionalUnitText(summary.averageDrivingVoltageVolts, unit: "V", fractionDigits: 2)
            )
        }
        return VoltageTrendSection(
            isVisible: isVisible,
            hasData: electrical.totalValidVoltageSampleCount > 0,
            observationStabilityScore: electrical.observationStabilityScore,
            formattedStabilityScore: AnalysisMetricFormatter.scoreText(electrical.observationStabilityScore),
            overallStartingMinText: AnalysisMetricFormatter.optionalUnitText(electrical.overallStartingMinimumVoltageVolts, unit: "V", fractionDigits: 2),
            overallStartingAvgText: AnalysisMetricFormatter.optionalUnitText(electrical.overallStartingAverageVoltageVolts, unit: "V", fractionDigits: 2),
            latestStartingMinText: AnalysisMetricFormatter.optionalUnitText(electrical.latestStartingMinimumVoltageVolts, unit: "V", fractionDigits: 2),
            overallIdleAvgText: AnalysisMetricFormatter.optionalUnitText(electrical.overallIdleAverageVoltageVolts, unit: "V", fractionDigits: 2),
            overallDrivingAvgText: AnalysisMetricFormatter.optionalUnitText(electrical.overallDrivingAverageVoltageVolts, unit: "V", fractionDigits: 2),
            overallDrivingMaxText: AnalysisMetricFormatter.optionalUnitText(electrical.overallDrivingMaximumVoltageVolts, unit: "V", fractionDigits: 2),
            sessionPoints: points,
            temperatureBandRows: bands,
            inspector: AnalysisCalculationInspectorPresentation.build(from: electrical.evidences.voltageTrends, definitions: definitions)
        )
    }

    /// バッテリー側 vs オルタネーター側 傾向切り分けセクションを構築します。
    ///
    /// 責務: 観察ステータスと既存要約キー・該当セッション件数を整形します。
    private static func buildSourceIsolationSection(
        _ electrical: ElectricalHealthAnalysisResult,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> SourceIsolationSection {
        let source = electrical.sourceTendency
        return SourceIsolationSection(
            isVisible: isVisible,
            batteryStatus: source.batteryStatus,
            batteryStatusKey: observationStatusKey(source.batteryStatus),
            batterySummaryKey: source.batterySummaryKey,
            lowStartingVoltageSessionCount: source.lowStartingVoltageSessionCount,
            alternatorStatus: source.alternatorStatus,
            alternatorStatusKey: observationStatusKey(source.alternatorStatus),
            alternatorSummaryKey: source.alternatorSummaryKey,
            lowChargingVoltageSessionCount: source.lowChargingVoltageSessionCount,
            highChargingVoltageSessionCount: source.highChargingVoltageSessionCount,
            isChargingVoltageUnstableObserved: source.isChargingVoltageUnstableTendencyObserved,
            inspector: AnalysisCalculationInspectorPresentation.build(from: electrical.evidences.sourceIsolation, definitions: definitions)
        )
    }

    /// 充電収支バランスセクションを構築します。
    ///
    /// 責務: 短距離比率・適正充電帯滞在時間・バランス指標を整形します。
    private static func buildChargingBalanceSection(
        _ electrical: ElectricalHealthAnalysisResult,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> ChargingBalanceSection {
        let balance = electrical.chargingBalance
        let statusKey = switch balance.status {
        case .insufficientData: "analysis.electrical.charging_balance.status.insufficient_data"
        case .balanced: "analysis.electrical.charging_balance.status.balanced"
        case .lowRecoveryTendency: "analysis.electrical.charging_balance.status.low_recovery_tendency"
        }
        return ChargingBalanceSection(
            isVisible: isVisible,
            status: balance.status,
            statusKey: statusKey,
            balanceScore: balance.balanceScore,
            formattedBalanceScore: AnalysisMetricFormatter.scoreText(balance.balanceScore),
            evaluatedTripCount: balance.evaluatedTripCount,
            shortTripCount: balance.shortTripCount,
            shortTripPercentText: AnalysisMetricFormatter.percentText(balance.shortTripRatio, fractionDigits: 1),
            adequateChargingDurationText: AnalysisMetricFormatter.durationText(balance.adequateChargingDurationSeconds),
            totalObservedDurationText: AnalysisMetricFormatter.durationText(balance.totalObservedDurationSeconds),
            adequateChargingPercentText: AnalysisMetricFormatter.percentText(balance.adequateChargingTimeRatio, fractionDigits: 1),
            inspector: AnalysisCalculationInspectorPresentation.build(from: electrical.evidences.chargingBalance, definitions: definitions)
        )
    }

    /// MIL 点灯／消去距離セクションを構築します。
    ///
    /// 責務: 未取得 `nil` を `0 km` に潰さず `"--"` として扱い、取得範囲内の記録表現を生成します。
    private static func buildDiagnosticSection(
        _ electrical: ElectricalHealthAnalysisResult,
        isVisible: Bool,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> DiagnosticDistanceSection {
        let history = electrical.diagnosticDistanceHistory
        let statusKey: String
        if history.hasPositiveMILOnDistance {
            statusKey = "analysis.electrical.mil.status.positive_observed"
        } else if history.latestMILOnDistanceKilometers != nil {
            statusKey = "analysis.electrical.mil.status.zero_observed"
        } else {
            statusKey = "analysis.electrical.mil.status.unavailable"
        }
        let entries = history.entries.map { entry in
            DiagnosticEntry(
                id: entry.sessionID,
                startedAt: entry.startedAt,
                milOnDistanceText: AnalysisMetricFormatter.unitTextOrDash(entry.milOnDistanceKilometers, unit: "km", fractionDigits: 0),
                sinceCodesClearedText: AnalysisMetricFormatter.unitTextOrDash(
                    entry.distanceSinceCodesClearedKilometers,
                    unit: "km",
                    fractionDigits: 0
                )
            )
        }
        return DiagnosticDistanceSection(
            isVisible: isVisible,
            latestMILOnDistanceText: AnalysisMetricFormatter.unitTextOrDash(
                history.latestMILOnDistanceKilometers,
                unit: "km",
                fractionDigits: 0
            ),
            maximumMILOnDistanceText: AnalysisMetricFormatter.optionalUnitText(
                history.maximumMILOnDistanceKilometers,
                unit: "km",
                fractionDigits: 0
            ),
            latestClearedDistanceText: AnalysisMetricFormatter.unitTextOrDash(
                history.latestDistanceSinceCodesClearedKilometers,
                unit: "km",
                fractionDigits: 0
            ),
            hasPositiveMILOnDistance: history.hasPositiveMILOnDistance,
            statusKey: statusKey,
            entries: entries,
            inspector: AnalysisCalculationInspectorPresentation.build(from: electrical.evidences.diagnosticDistance, definitions: definitions)
        )
    }

    /// 電源/充電観察ステータスに対応するローカライズキーを返します。
    ///
    /// 責務: 診断断定表現を避けた客観観察ラベルキーを返します。
    private static func observationStatusKey(
        _ status: ElectricalHealthAnalysisResult.SourceTendencyAssessment.ObservationStatus
    ) -> String {
        switch status {
        case .insufficientData: "analysis.electrical.observation_status.insufficient_data"
        case .stable: "analysis.electrical.observation_status.stable"
        case .attentionRecommended: "analysis.electrical.observation_status.attention_recommended"
        }
    }
}
