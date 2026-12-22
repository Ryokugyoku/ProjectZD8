import Foundation

/// 電装・ヘルス解析ポリシーが算出する統合分析結果です。
nonisolated public struct ElectricalHealthAnalysisResult: Equatable, Sendable {
    /// セッション単位の ECU 電圧 3 ラインおよび外気温データ点です。
    nonisolated public struct SessionVoltageTrend: Equatable, Identifiable, Sendable {
        /// セッション識別子です。
        public let sessionID: ConnectionSessionID
        /// セッション開始日時です。
        public let startedAt: Date
        /// セッション有効外気温（°C）です。未取得時は `nil`。
        public let ambientTemperatureCelsius: Double?
        /// 外気温帯区分です。未取得時は `nil`。
        public let temperatureBand: ElectricalAmbientTemperatureBand?
        /// 始動・クランキング相当の最低電圧（V）です。
        public let startingMinimumVoltageVolts: Double?
        /// クランキング回転数条件（`rpm < 600`）で始動最低電圧を抽出したかを示します。
        public let usedCrankingRPMWindow: Bool
        /// アイドリング時の平均電圧（V）です。
        public let idleAverageVoltageVolts: Double?
        /// 走行・充電時の平均電圧（V）です。
        public let drivingAverageVoltageVolts: Double?
        /// 走行・充電時の最大電圧（V）です。
        public let drivingMaximumVoltageVolts: Double?
        /// 有効 ECU 電圧サンプル数です。
        public let validVoltageSampleCount: Int

        /// `Identifiable` が使用するセッション識別子です。
        public var id: ConnectionSessionID { sessionID }

        /// セッション単位の電圧トレンド点を生成します。
        ///
        /// 責務: 1 セッションから抽出した 3 ライン電圧と外気温情報を不変なグラフ・集計点として保持します。
        public init(
            sessionID: ConnectionSessionID,
            startedAt: Date,
            ambientTemperatureCelsius: Double?,
            temperatureBand: ElectricalAmbientTemperatureBand?,
            startingMinimumVoltageVolts: Double?,
            usedCrankingRPMWindow: Bool,
            idleAverageVoltageVolts: Double?,
            drivingAverageVoltageVolts: Double?,
            drivingMaximumVoltageVolts: Double?,
            validVoltageSampleCount: Int
        ) {
            self.sessionID = sessionID
            self.startedAt = startedAt
            self.ambientTemperatureCelsius = ambientTemperatureCelsius
            self.temperatureBand = temperatureBand
            self.startingMinimumVoltageVolts = startingMinimumVoltageVolts
            self.usedCrankingRPMWindow = usedCrankingRPMWindow
            self.idleAverageVoltageVolts = idleAverageVoltageVolts
            self.drivingAverageVoltageVolts = drivingAverageVoltageVolts
            self.drivingMaximumVoltageVolts = drivingMaximumVoltageVolts
            self.validVoltageSampleCount = max(0, validVoltageSampleCount)
        }
    }

    /// 外気温帯別の始動最低電圧および充電電圧サマリーです。
    nonisolated public struct TemperatureBandVoltageSummary: Equatable, Identifiable, Sendable {
        /// 外気温帯区分です。
        public let band: ElectricalAmbientTemperatureBand
        /// 当該温度帯に分類された有効電圧セッション数です。
        public let sessionCount: Int
        /// 当該温度帯における始動最低電圧の最小値（V）です。
        public let minimumStartingVoltageVolts: Double?
        /// 当該温度帯における始動最低電圧の平均値（V）です。
        public let averageStartingVoltageVolts: Double?
        /// 当該温度帯における最新セッションの始動最低電圧（V）です。
        public let latestStartingVoltageVolts: Double?
        /// 当該温度帯における走行時平均充電電圧（V）です。
        public let averageDrivingVoltageVolts: Double?

        /// `Identifiable` が使用する温度帯識別子です。
        public var id: ElectricalAmbientTemperatureBand { band }

        /// 外気温帯別の電圧サマリーを生成します。
        ///
        /// 責務: 指定温度帯における始動電圧・充電電圧の代表統計を保持します。
        public init(
            band: ElectricalAmbientTemperatureBand,
            sessionCount: Int,
            minimumStartingVoltageVolts: Double?,
            averageStartingVoltageVolts: Double?,
            latestStartingVoltageVolts: Double?,
            averageDrivingVoltageVolts: Double?
        ) {
            self.band = band
            self.sessionCount = max(0, sessionCount)
            self.minimumStartingVoltageVolts = minimumStartingVoltageVolts
            self.averageStartingVoltageVolts = averageStartingVoltageVolts
            self.latestStartingVoltageVolts = latestStartingVoltageVolts
            self.averageDrivingVoltageVolts = averageDrivingVoltageVolts
        }
    }

    /// バッテリー側とオルタネーター側の客観的な電圧傾向切り分け結果です。
    nonisolated public struct SourceTendencyAssessment: Equatable, Sendable {
        /// 電装傾向の観察ステータスです。
        nonisolated public enum ObservationStatus: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
            /// 判定に必要な観測データが不足しています。
            case insufficientData
            /// 取得範囲内で基準範囲内の安定推移が観測されています。
            case stable
            /// 低下または変動傾向が観測されており実車点検の目安となります。
            case attentionRecommended
        }

        /// バッテリー側（始動時電圧）の観察ステータスです。
        public let batteryStatus: ObservationStatus
        /// バッテリー側の客観的要約ローカライズキーです。
        public let batterySummaryKey: String
        /// 始動時最低電圧の低下傾向（`10.5 V` 未満）が観測されたかを示します。
        public let isLowStartingVoltageTendencyObserved: Bool
        /// 始動時最低電圧がしきい値未満だったセッション数です。
        public let lowStartingVoltageSessionCount: Int
        /// オルタネーター側（走行・充電時電圧）の観察ステータスです。
        public let alternatorStatus: ObservationStatus
        /// オルタネーター側の客観的要約ローカライズキーです。
        public let alternatorSummaryKey: String
        /// 走行中充電電圧の低位推移傾向（`13.2 V` 未満）が観測されたかを示します。
        public let isLowChargingVoltageTendencyObserved: Bool
        /// 走行中充電電圧の高位推移傾向（`15.0 V` 超）が観測されたかを示します。
        public let isHighChargingVoltageTendencyObserved: Bool
        /// 走行中充電電圧の変動幅拡大傾向が観測されたかを示します。
        public let isChargingVoltageUnstableTendencyObserved: Bool
        /// 走行時平均電圧が下限未満だったセッション数です。
        public let lowChargingVoltageSessionCount: Int
        /// 走行時最大電圧が上限超だったセッション数です。
        public let highChargingVoltageSessionCount: Int

        /// バッテリー側 vs オルタネーター側の傾向切り分け結果を生成します。
        ///
        /// 責務: 始動電圧低下と走行充電電圧の基準外域を独立した客観観察フラグとして保持します。
        public init(
            batteryStatus: ObservationStatus,
            batterySummaryKey: String,
            isLowStartingVoltageTendencyObserved: Bool,
            lowStartingVoltageSessionCount: Int,
            alternatorStatus: ObservationStatus,
            alternatorSummaryKey: String,
            isLowChargingVoltageTendencyObserved: Bool,
            isHighChargingVoltageTendencyObserved: Bool,
            isChargingVoltageUnstableTendencyObserved: Bool,
            lowChargingVoltageSessionCount: Int,
            highChargingVoltageSessionCount: Int
        ) {
            self.batteryStatus = batteryStatus
            self.batterySummaryKey = batterySummaryKey
            self.isLowStartingVoltageTendencyObserved = isLowStartingVoltageTendencyObserved
            self.lowStartingVoltageSessionCount = max(0, lowStartingVoltageSessionCount)
            self.alternatorStatus = alternatorStatus
            self.alternatorSummaryKey = alternatorSummaryKey
            self.isLowChargingVoltageTendencyObserved = isLowChargingVoltageTendencyObserved
            self.isHighChargingVoltageTendencyObserved = isHighChargingVoltageTendencyObserved
            self.isChargingVoltageUnstableTendencyObserved = isChargingVoltageUnstableTendencyObserved
            self.lowChargingVoltageSessionCount = max(0, lowChargingVoltageSessionCount)
            self.highChargingVoltageSessionCount = max(0, highChargingVoltageSessionCount)
        }
    }

    /// 短距離走行比率と適正充電電圧帯滞在時間から算出する充電収支バランス結果です。
    nonisolated public struct ChargingBalanceSummary: Equatable, Sendable {
        /// 充電収支バランスの観察ステータスです。
        nonisolated public enum BalanceStatus: String, CaseIterable, Codable, Equatable, Hashable, Sendable {
            /// 判定に必要な観測データが不足しています。
            case insufficientData
            /// 充電時間と走行距離のバランスが保たれています。
            case balanced
            /// 短距離走行比率の高さまたは適正充電帯滞在の少なさにより充電回復不足傾向が見られます。
            case lowRecoveryTendency
        }

        /// 充電収支バランスステータスです。
        public let status: BalanceStatus
        /// 充電収支バランス指標（`0...100`）です。データ不足時は `nil`。
        public let balanceScore: Double?
        /// 距離または走行時間で短距離判定できたセッション数です。
        public let evaluatedTripCount: Int
        /// 短距離走行に該当したセッション数です。
        public let shortTripCount: Int
        /// 短距離走行比率（`0...1`）です。評価対象 0 件時は `nil`。
        public let shortTripRatio: Double?
        /// 観測された合計電圧計測時間（秒）です。
        public let totalObservedDurationSeconds: Double
        /// 適正充電電圧帯（`13.2...15.0 V`）に滞在した時間（秒）です。
        public let adequateChargingDurationSeconds: Double
        /// 適正充電電圧帯滞在比率（`0...1`）です。電圧サンプル 0 件時は `nil`。
        public let adequateChargingTimeRatio: Double?

        /// 充電収支バランス結果を生成します。
        ///
        /// 責務: 適正充電帯滞在時間比率・短距離走行比率・総合バランス指標を保持します。
        public init(
            status: BalanceStatus,
            balanceScore: Double?,
            evaluatedTripCount: Int,
            shortTripCount: Int,
            shortTripRatio: Double?,
            totalObservedDurationSeconds: Double,
            adequateChargingDurationSeconds: Double,
            adequateChargingTimeRatio: Double?
        ) {
            self.status = status
            self.balanceScore = balanceScore
            self.evaluatedTripCount = max(0, evaluatedTripCount)
            self.shortTripCount = max(0, shortTripCount)
            self.shortTripRatio = shortTripRatio
            self.totalObservedDurationSeconds = max(0, totalObservedDurationSeconds)
            self.adequateChargingDurationSeconds = max(0, adequateChargingDurationSeconds)
            self.adequateChargingTimeRatio = adequateChargingTimeRatio
        }
    }

    /// MIL 点灯距離（`01/21`）および DTC 消去後距離（`01/31`）の履歴サマリーです。
    nonisolated public struct DiagnosticDistanceHistory: Equatable, Sendable {
        /// セッションごとの MIL / DTC 消去後距離観測点です。
        nonisolated public struct Entry: Equatable, Identifiable, Sendable {
            /// セッション識別子です。
            public let sessionID: ConnectionSessionID
            /// セッション開始日時です。
            public let startedAt: Date
            /// MIL 点灯走行距離（`01/21`, km）です。未取得時は `nil`。
            public let milOnDistanceKilometers: Double?
            /// DTC 消去後走行距離（`01/31`, km）です。未取得時は `nil`。
            public let distanceSinceCodesClearedKilometers: Double?

            /// `Identifiable` が使用するセッション識別子です。
            public var id: ConnectionSessionID { sessionID }

            /// 1 セッション分の距離履歴点を生成します。
            ///
            /// 責務: 未取得を `0` に丸めず、`01/21` と `01/31` の取得値をそのまま保持します。
            public init(
                sessionID: ConnectionSessionID,
                startedAt: Date,
                milOnDistanceKilometers: Double?,
                distanceSinceCodesClearedKilometers: Double?
            ) {
                self.sessionID = sessionID
                self.startedAt = startedAt
                self.milOnDistanceKilometers = milOnDistanceKilometers
                self.distanceSinceCodesClearedKilometers = distanceSinceCodesClearedKilometers
            }
        }

        /// 取得範囲内で最新の MIL 点灯走行距離（km）です。未取得時は `nil`。
        public let latestMILOnDistanceKilometers: Double?
        /// 取得範囲内で最大の MIL 点灯走行距離（km）です。未取得時は `nil`。
        public let maximumMILOnDistanceKilometers: Double?
        /// 取得範囲内で最新の DTC 消去後走行距離（km）です。未取得時は `nil`。
        public let latestDistanceSinceCodesClearedKilometers: Double?
        /// 取得範囲内で正の MIL 点灯走行距離（`> 0 km`）が観測されたかを示します。
        public let hasPositiveMILOnDistance: Bool
        /// 時系列昇順の観測履歴配列です（少なくとも片方が取得されたセッションのみ）。
        public let entries: [Entry]

        /// MIL / DTC 消去後距離の履歴サマリーを生成します。
        ///
        /// 責務: `01/21`・`01/31` の最新値・最大値・時系列履歴をまとめて保持します。
        public init(
            latestMILOnDistanceKilometers: Double?,
            maximumMILOnDistanceKilometers: Double?,
            latestDistanceSinceCodesClearedKilometers: Double?,
            hasPositiveMILOnDistance: Bool,
            entries: [Entry]
        ) {
            self.latestMILOnDistanceKilometers = latestMILOnDistanceKilometers
            self.maximumMILOnDistanceKilometers = maximumMILOnDistanceKilometers
            self.latestDistanceSinceCodesClearedKilometers = latestDistanceSinceCodesClearedKilometers
            self.hasPositiveMILOnDistance = hasPositiveMILOnDistance
            self.entries = entries
        }
    }

    /// 電装・ヘルス解析の各カードに対応する `ⓘ` 算出根拠記述子セットです。
    nonisolated public struct EvidenceSet: Equatable, Sendable {
        /// ECU 電圧 3 ライン × 外気温トレンドの算出根拠です。
        public let voltageTrends: CalculationEvidenceDescriptor
        /// バッテリー側 vs オルタネーター側切り分けの算出根拠です。
        public let sourceIsolation: CalculationEvidenceDescriptor
        /// 充電収支バランスの算出根拠です。
        public let chargingBalance: CalculationEvidenceDescriptor
        /// MIL 点灯距離・DTC 消去後距離履歴の算出根拠です。
        public let diagnosticDistance: CalculationEvidenceDescriptor

        /// 算出根拠記述子セットを生成します。
        ///
        /// 責務: 電装・ヘルス画面の全 4 セクションに対する算出根拠を保持します。
        public init(
            voltageTrends: CalculationEvidenceDescriptor,
            sourceIsolation: CalculationEvidenceDescriptor,
            chargingBalance: CalculationEvidenceDescriptor,
            diagnosticDistance: CalculationEvidenceDescriptor
        ) {
            self.voltageTrends = voltageTrends
            self.sourceIsolation = sourceIsolation
            self.chargingBalance = chargingBalance
            self.diagnosticDistance = diagnosticDistance
        }
    }

    /// 解析対象となった入力セッション数です。
    public let analyzedSessionCount: Int
    /// 有効な ECU 電圧サンプルの合計数です。
    public let totalValidVoltageSampleCount: Int
    /// 全セッションを通じた始動時最低電圧の最小値（V）です。
    public let overallStartingMinimumVoltageVolts: Double?
    /// 全セッションを通じた始動時最低電圧の平均値（V）です。
    public let overallStartingAverageVoltageVolts: Double?
    /// 最新セッションの始動時最低電圧（V）です。
    public let latestStartingMinimumVoltageVolts: Double?
    /// 全セッションを通じたアイドリング時平均電圧（V）です。
    public let overallIdleAverageVoltageVolts: Double?
    /// 全セッションを通じた走行・充電時平均電圧（V）です。
    public let overallDrivingAverageVoltageVolts: Double?
    /// 全セッションを通じた走行・充電時最大電圧（V）です。
    public let overallDrivingMaximumVoltageVolts: Double?
    /// 電装系の観察安定指標（`0...100`）です。電圧サンプル不在時は `nil`。
    public let observationStabilityScore: Double?
    /// 時系列昇順のセッション別電圧 3 ライン推移です。
    public let sessionTrends: [SessionVoltageTrend]
    /// 外気温帯別の始動最低電圧推移サマリーです。
    public let temperatureBandSummaries: [TemperatureBandVoltageSummary]
    /// バッテリー側 vs オルタネーター側の客観的傾向切り分けです。
    public let sourceTendency: SourceTendencyAssessment
    /// 充電収支バランス集計です。
    public let chargingBalance: ChargingBalanceSummary
    /// MIL 点灯距離および DTC 消去後距離の履歴です。
    public let diagnosticDistanceHistory: DiagnosticDistanceHistory
    /// 各指標の `ⓘ` 算出根拠記述子セットです。
    public let evidences: EvidenceSet

    /// 電装・ヘルス解析結果を生成します。
    ///
    /// 責務: 電圧 3 ライン・温度帯別集計・電源/充電切り分け・充電収支・MIL/消去履歴・算出根拠を一括保持します。
    public init(
        analyzedSessionCount: Int,
        totalValidVoltageSampleCount: Int,
        overallStartingMinimumVoltageVolts: Double?,
        overallStartingAverageVoltageVolts: Double?,
        latestStartingMinimumVoltageVolts: Double?,
        overallIdleAverageVoltageVolts: Double?,
        overallDrivingAverageVoltageVolts: Double?,
        overallDrivingMaximumVoltageVolts: Double?,
        observationStabilityScore: Double?,
        sessionTrends: [SessionVoltageTrend],
        temperatureBandSummaries: [TemperatureBandVoltageSummary],
        sourceTendency: SourceTendencyAssessment,
        chargingBalance: ChargingBalanceSummary,
        diagnosticDistanceHistory: DiagnosticDistanceHistory,
        evidences: EvidenceSet
    ) {
        self.analyzedSessionCount = max(0, analyzedSessionCount)
        self.totalValidVoltageSampleCount = max(0, totalValidVoltageSampleCount)
        self.overallStartingMinimumVoltageVolts = overallStartingMinimumVoltageVolts
        self.overallStartingAverageVoltageVolts = overallStartingAverageVoltageVolts
        self.latestStartingMinimumVoltageVolts = latestStartingMinimumVoltageVolts
        self.overallIdleAverageVoltageVolts = overallIdleAverageVoltageVolts
        self.overallDrivingAverageVoltageVolts = overallDrivingAverageVoltageVolts
        self.overallDrivingMaximumVoltageVolts = overallDrivingMaximumVoltageVolts
        self.observationStabilityScore = observationStabilityScore
        self.sessionTrends = sessionTrends
        self.temperatureBandSummaries = temperatureBandSummaries
        self.sourceTendency = sourceTendency
        self.chargingBalance = chargingBalance
        self.diagnosticDistanceHistory = diagnosticDistanceHistory
        self.evidences = evidences
    }
}
