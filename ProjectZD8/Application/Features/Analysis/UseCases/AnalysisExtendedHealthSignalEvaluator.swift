import Foundation
import ZD8Domain

/// 各系統の拡張診断結果（Tier 1）から全体解析ハブ向けの早期不調兆候を決定論的に評価する純粋評価器です。
nonisolated enum AnalysisExtendedHealthSignalEvaluator {
    /// 単一系統における早期不調兆候の注目件数とスコア減点量の評価結果です。
    struct Signal: Equatable, Sendable {
        /// 検知された早期不調兆候の件数です。
        let attentionCount: Int
        /// 観察安定スコアへ適用する減点量（上限 `40.0`）です。
        let scorePenalty: Double

        /// 異常兆候が存在しないことを示す空シグナルです。
        static let none = Signal(attentionCount: 0, scorePenalty: 0.0)
    }

    private static let maxPenalty = 40.0

    /// 指定系統の拡張診断スナップショットから早期不調兆候を評価します。
    ///
    /// 責務: 系統種別に応じた閾値判定を適用し、非有限値防御および上限 `40.0` クランプ済みの `Signal` を返します。
    /// - Parameters:
    ///   - system: 評価対象の解析系統。
    ///   - extendedSnapshot: 全 5 系統の拡張診断スナップショット。
    /// - Returns: 検知された注目件数と減点量。
    static func evaluate(
        system: AnalysisHubSystemKind,
        extendedSnapshot: AnalysisWorkspaceExtendedSnapshot
    ) -> Signal {
        switch system {
        case .engine:
            evaluateEngine(extendedSnapshot)
        case .thermalManagement:
            evaluateThermal(extendedSnapshot.thermalExtended)
        case .drivetrain:
            evaluateDrivetrain(extendedSnapshot.drivetrainExtended)
        case .drivingBehavior:
            evaluateDriving(extendedSnapshot.drivingChassisDynamics)
        case .electrical:
            evaluateElectrical(extendedSnapshot.electricalExtended)
        }
    }

    /// 指定系統の早期不調検知時にハブカードへ設定する注目要約ローカライズキーを返します。
    ///
    /// 責務: `AnalysisPresentationTextCatalog` および `Localizable.xcstrings` 定義済みの attention キーへ写像します。
    /// - Parameter kind: 対象の解析系統。
    /// - Returns: 対応する注目要約ローカライズキー。
    static func attentionHighlightKey(for kind: AnalysisHubSystemKind) -> String {
        switch kind {
        case .engine: "analysis.hub.system.engine.highlight.attention"
        case .thermalManagement: "analysis.hub.system.thermal.highlight.attention"
        case .drivetrain: "analysis.hub.system.drivetrain.highlight.attention"
        case .drivingBehavior: "analysis.hub.system.driving.highlight.attention"
        case .electrical: "analysis.hub.system.electrical.highlight.attention"
        }
    }

    /// エンジン系統の Tier 1 拡張指標（失火・ラフネス偏り・ノック・VVT 追従遅れ）を評価します。
    ///
    /// 責務: 気筒別失火、気筒間ラフネス偏り、ノック遅角/補正、VVT 偏差の 4 項目を評価します。
    private static func evaluateEngine(_ snapshot: AnalysisWorkspaceExtendedSnapshot) -> Signal {
        var attention = 0
        var penalty = 0.0

        if !snapshot.engineCylinderRoughness.misfire.occurredCylinders.isEmpty {
            attention += 1
            penalty += 20.0
        }
        let roughness = snapshot.engineCylinderRoughness.roughness
        if isFiniteAtLeast(roughness.interCylinderMedianRange, threshold: 3.0)
            || isFiniteAtLeast(roughness.peakValue, threshold: 10.0) {
            attention += 1
            penalty += 12.0
        }
        if hasKnockSignal(snapshot.engineVVTAndKnock.knock) {
            attention += 1
            penalty += 12.0
        }
        if snapshot.engineVVTAndKnock.allChannels.contains(where: {
            isFiniteAtLeast($0.deviation?.p95AbsoluteDeviationDegrees, threshold: 5.0)
        }) {
            attention += 1
            penalty += 10.0
        }

        return clampedSignal(attentionCount: attention, penalty: penalty)
    }

    /// ノック遅角またはノック補正の早期不調兆候があるかを判定します。
    ///
    /// 責務: 遅角量の絶対値超過またはノック補正学習値の負側低下を検出します。
    private static func hasKnockSignal(
        _ knock: EngineVVTAndKnockDiagnosticsPolicy.KnockDiagnosticsObservation
    ) -> Bool {
        if let retard = knock.retard?.summary {
            let triggered = isFiniteAbsAtLeast(retard.p95, threshold: 2.0)
                || isFiniteAbsAtLeast(retard.minimum, threshold: 3.0)
                || isFiniteAbsAtLeast(retard.maximum, threshold: 3.0)
            if triggered {
                return true
            }
        }
        if let correction = knock.correction?.summary,
           isFiniteAtMost(correction.minimum, threshold: -2.0) {
            return true
        }
        return false
    }

    /// 熱マネジメント系統の Tier 1 拡張指標（触媒・MT/デフ油温・IC 出口・DPF・ファン）を評価します。
    ///
    /// 責務: 高温負荷および冷却ファン高負荷張り付きの 5 項目を評価します。
    private static func evaluateThermal(_ thermal: ThermalExtendedDiagnosticsPolicy.Result) -> Signal {
        var attention = 0
        var penalty = 0.0

        if isFiniteAtLeast(thermal.catalystTemperatureB1S1?.p95Value, threshold: 900.0)
            || isFiniteAtLeast(thermal.catalystTemperatureB1S1?.maxValue, threshold: 950.0) {
            attention += 1
            penalty += 15.0
        }
        if isFiniteAtLeast(thermal.mtDifferentialOilTemperature?.p95Value, threshold: 115.0)
            || isFiniteAtLeast(thermal.mtDifferentialOilTemperature?.maxValue, threshold: 125.0) {
            attention += 1
            penalty += 15.0
        }
        if isFiniteAtLeast(thermal.intercoolerOutletTemperature?.p95Value, threshold: 65.0) {
            attention += 1
            penalty += 8.0
        }
        if isFiniteAtLeast(thermal.dieselParticulateFilterTemperature?.p95Value, threshold: 650.0) {
            attention += 1
            penalty += 15.0
        }
        if isFiniteAtLeast(thermal.coolingFanDuty?.medianValue, threshold: 80.0) {
            attention += 1
            penalty += 10.0
        }

        return clampedSignal(attentionCount: attention, penalty: penalty)
    }

    /// 駆動・ミッション系統の Tier 1 拡張指標（トルコン過大スリップ・ライン圧異常低下）を評価します。
    ///
    /// 責務: サンプル件数下限を満たすトルコン結合結果およびライン圧から不調兆候を検出します。
    private static func evaluateDrivetrain(_ drivetrain: DrivetrainExtendedDiagnosticsResult) -> Signal {
        var attention = 0
        var penalty = 0.0

        if let torqueConverter = drivetrain.torqueConverter, torqueConverter.joinedPairCount >= 5 {
            let highSlip = isFiniteAtLeast(torqueConverter.slipRPMStatistics?.p95, threshold: 600.0)
            let lowRatio = isFiniteLessThan(torqueConverter.speedRatioStatistics?.median, threshold: 0.75)
            if highSlip || lowRatio {
                attention += 1
                penalty += 15.0
            }
        }
        if let linePressure = drivetrain.linePressure,
           linePressure.statistics.sampleCount >= 5,
           isLowLinePressure(minimum: linePressure.statistics.minimum, unit: linePressure.unit) {
            attention += 1
            penalty += 15.0
        }

        return clampedSignal(attentionCount: attention, penalty: penalty)
    }

    /// ライン圧の最小値が異常低下閾値（`100.0 kPa` / `0.1 MPa` 相当）以下か判定します。
    ///
    /// 責務: `MPa` / `bar` 単位が渡された場合も `kPa` へ正規化して誤検知・見逃しを防ぎます。
    private static func isLowLinePressure(minimum: Double, unit: String) -> Bool {
        guard minimum.isFinite else { return false }
        let normalizedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let minimumKPa: Double
        switch normalizedUnit {
        case "mpa":
            minimumKPa = minimum * 1000.0
        case "bar":
            minimumKPa = minimum * 100.0
        default:
            minimumKPa = minimum
        }
        return minimumKPa <= 100.0
    }

    /// 走行・ドライビング系統の Tier 1 拡張指標（4 輪車輪速差・ブレーキ固着・舵角中立ズレ）を評価します。
    ///
    /// 責務: 輪間速度差、ブレーキスイッチ高 ON 率、舵角中央値偏位の 3 項目を評価します。
    private static func evaluateDriving(_ driving: DrivingChassisDynamicsResult) -> Signal {
        var attention = 0
        var penalty = 0.0

        if isFiniteAtLeast(driving.wheelSpeeds?.leftRightDifference?.p95Value, threshold: 4.0)
            || isFiniteAtLeast(driving.wheelSpeeds?.frontRearDifference?.p95Value, threshold: 5.0) {
            attention += 1
            penalty += 15.0
        }
        if let brake = driving.brakeSwitch,
           brake.sampleCount >= 10,
           isFiniteAtLeast(brake.onSampleRatio, threshold: 0.85) {
            attention += 1
            penalty += 12.0
        }
        if let steering = driving.steeringAngle,
           steering.sampleCount >= 20,
           isFiniteAbsAtLeast(steering.statistics.medianValue, threshold: 15.0) {
            attention += 1
            penalty += 10.0
        }

        return clampedSignal(attentionCount: attention, penalty: penalty)
    }

    /// 電装・ヘルス系統の Tier 1 拡張指標（SOC 低下・高温・オルタ高負荷・持続的放電）を評価します。
    ///
    /// 責務: バッテリー充電率低下、バッテリー高温、オルタネーター張り付き、放電傾向を評価します。
    private static func evaluateElectrical(_ electrical: ElectricalExtendedDiagnosticsResult) -> Signal {
        var attention = 0
        var penalty = 0.0

        if isFiniteAtMost(electrical.batterySOC?.statistics.minimum, threshold: 50.0)
            || isFiniteAtMost(electrical.batterySOC?.statistics.median, threshold: 60.0) {
            attention += 1
            penalty += 15.0
        }
        if isFiniteAtLeast(electrical.batteryTemperature?.statistics.p95, threshold: 50.0) {
            attention += 1
            penalty += 12.0
        }
        if isFiniteAtLeast(electrical.alternatorDuty?.statistics.median, threshold: 85.0) {
            attention += 1
            penalty += 12.0
        }
        if let current = electrical.batteryCurrent,
           current.statistics.sampleCount >= 10,
           isFiniteAtMost(current.statistics.median, threshold: -10.0) {
            attention += 1
            penalty += 12.0
        }

        return clampedSignal(attentionCount: attention, penalty: penalty)
    }

    /// 値が有限かつ `>= threshold` であるかを判定します。
    ///
    /// 責務: `NaN` / `Inf` 混入時の誤検知を防ぎつつ下限以上判定を行います。
    private static func isFiniteAtLeast(_ value: Double?, threshold: Double) -> Bool {
        guard let value, value.isFinite else { return false }
        return value >= threshold
    }

    /// 値が有限かつ `<= threshold` であるかを判定します。
    ///
    /// 責務: `NaN` / `Inf` 混入時の誤検知を防ぎつつ上限以下判定を行います。
    private static func isFiniteAtMost(_ value: Double?, threshold: Double) -> Bool {
        guard let value, value.isFinite else { return false }
        return value <= threshold
    }

    /// 値が有限かつ `< threshold` であるかを判定します。
    ///
    /// 責務: `NaN` / `Inf` 混入時の誤検知を防ぎつつ未満判定を行います。
    private static func isFiniteLessThan(_ value: Double?, threshold: Double) -> Bool {
        guard let value, value.isFinite else { return false }
        return value < threshold
    }

    /// 値が有限かつ `abs(value) >= threshold` であるかを判定します。
    ///
    /// 責務: `NaN` / `Inf` 混入時の誤検知を防ぎつつ絶対値閾値判定を行います。
    private static func isFiniteAbsAtLeast(_ value: Double?, threshold: Double) -> Bool {
        guard let value, value.isFinite else { return false }
        return abs(value) >= threshold
    }

    /// 注目件数と減点量を安全範囲へ丸めた `Signal` を生成します。
    ///
    /// 責務: 減点量の上限 `40.0` クランプと非有限値防御を保証します。
    private static func clampedSignal(attentionCount: Int, penalty: Double) -> Signal {
        let safePenalty = penalty.isFinite ? min(max(0.0, penalty), maxPenalty) : 0.0
        return Signal(attentionCount: max(0, attentionCount), scorePenalty: safePenalty)
    }
}
