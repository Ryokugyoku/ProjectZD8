import Foundation
import ZD8Domain

/// 走行・ドライビング系統（#16）の Tier 1 シャシー拡張診断結果を iOS / macOS 共通の表示用値へ変換する純粋プレゼンテーションモデルです。
nonisolated struct DrivingExtendedAnalysisPresentation: Equatable, Sendable {
    /// ブレーキ油圧・輪間速度差・横G・前後G・ヨーレート向けの連続値表示セクションです。
    nonisolated struct ContinuousMetricSection: Equatable, Sendable {
        /// 有効データが存在しセクションを表示すべきかを示します（0 件時は `false`）。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// 表示単位文字列です。
        let unit: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// 等幅表示用のサンプル件数文字列です。
        let sampleCountText: String
        /// 最小値文字列です（欠測時は `"--"`）。
        let minText: String
        /// 中央値文字列です（欠測時は `"--"`）。
        let medianText: String
        /// 95 パーセンタイル値文字列です（欠測時は `"--"`）。
        let p95Text: String
        /// 最大値文字列です（欠測時は `"--"`）。
        let maxText: String
        /// 最新値文字列です（欠測時は `"--"`）。
        let latestText: String
        /// 算出根拠 `ⓘ` インスペクターです（0 件時は `nil`）。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// ステアリング舵角の拡張診断表示セクションです。
    nonisolated struct SteeringSection: Equatable, Sendable {
        /// 有効舵角データが存在し表示すべきかを示します（0 件時は `false`）。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// 舵角単位文字列です（原則 `"°"`）。
        let unit: String
        /// 有効サンプル件数です。
        let sampleCount: Int
        /// 等幅表示用のサンプル件数文字列です。
        let sampleCountText: String
        /// 最小値文字列です（欠測時は `"--"`）。
        let minAngleText: String
        /// 中央値文字列です（欠測時は `"--"`）。
        let medianAngleText: String
        /// 95 パーセンタイル値文字列です（欠測時は `"--"`）。
        let p95AngleText: String
        /// 最大値文字列です（欠測時は `"--"`）。
        let maxAngleText: String
        /// 最新値文字列です（欠測時は `"--"`）。
        let latestAngleText: String
        /// 左方向最大操舵角文字列です（欠測時は `"--"`）。
        let maxLeftAngleText: String
        /// 右方向最大操舵角（絶対値）文字列です（欠測時は `"--"`）。
        let maxRightAngleText: String
        /// 左右最大絶対操舵角文字列です（欠測時は `"--"`）。
        let maxAbsoluteAngleText: String
        /// 算出根拠 `ⓘ` インスペクターです（0 件時は `nil`）。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// ブレーキスイッチ作動回数・滞在秒数の拡張診断表示セクションです。
    nonisolated struct BrakeSwitchSection: Equatable, Sendable {
        /// 有効ブレーキスイッチデータが存在し表示すべきかを示します（0 件時は `false`）。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// 有効サンプル総数です。
        let sampleCount: Int
        /// 等幅表示用のサンプル件数文字列です。
        let sampleCountText: String
        /// ON 判定サンプル件数です。
        let onSampleCount: Int
        /// ON 立ち上がり回数です。
        let onEventCount: Int
        /// 等幅表示用の ON 回数文字列です（0 件時は `"--"`）。
        let onEventCountText: String
        /// ON サンプル割合（`0.0...1.0`）です（0 件時は `nil`）。
        let onSampleRatio: Double?
        /// ON サンプル割合の百分率文字列です（0 件時は `"--"`）。
        let onRatioPercentText: String
        /// 積算 ON 秒数です（0 件時は `nil`）。
        let onTotalSeconds: TimeInterval?
        /// 秒単位の ON 秒数文字列です（例: `"14.2 s"`、0 件時は `"--"`）。
        let onTotalSecondsText: String
        /// 継続時間整形済みの ON 時間文字列です（0 件時は `"--"`）。
        let onTotalDurationText: String
        /// 秒単位の有効観測時間文字列です（0 件時は `"--"`）。
        let totalObservedSecondsText: String
        /// 継続時間整形済みの有効観測時間文字列です（0 件時は `"--"`）。
        let totalObservedDurationText: String
        /// 実測サンプリング間隔の中央値（秒）です。
        let medianGapSeconds: TimeInterval?
        /// 実測中央間隔の整形文字列です（算出不能時は `"--"`）。
        let medianGapText: String
        /// 算出根拠 `ⓘ` インスペクターです（0 件時は `nil`）。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 4 輪車輪速の 1 輪分表示項目です（単位表記 `"km/h"` 統一）。
    nonisolated struct WheelSpeedCornerItem: Equatable, Identifiable, Sendable {
        /// 車輪位置識別子です。
        nonisolated enum Corner: String, CaseIterable, Sendable {
            /// 前左輪（FL）です。
            case frontLeft
            /// 前右輪（FR）です。
            case frontRight
            /// 後左輪（RL）です。
            case rearLeft
            /// 後右輪（RR）です。
            case rearRight
        }

        /// `Identifiable` 用識別子です。
        let id: Corner
        /// 車輪位置ラベルのローカライズキーです。
        let titleKey: String
        /// 当該輪に 1 件以上の実測データがあるかを示します。
        let hasData: Bool
        /// 全 4 輪で統一された単位表記（`"km/h"`）です。
        let unit: String
        /// 当該輪の有効サンプル件数です。
        let sampleCount: Int
        /// 等幅表示用のサンプル件数文字列です。
        let sampleCountText: String
        /// 最小車輪速文字列です（欠測時は `"--"`）。
        let minText: String
        /// 中央値車輪速文字列です（欠測時は `"--"`）。
        let medianText: String
        /// 95 パーセンタイル車輪速文字列です（欠測時は `"--"`）。
        let p95Text: String
        /// 最大車輪速文字列です（欠測時は `"--"`）。
        let maxText: String
        /// 最新車輪速文字列です（欠測時は `"--"`）。
        let latestText: String
        /// 算出根拠 `ⓘ` インスペクターです（欠測時は `nil`）。
        let inspector: AnalysisCalculationInspectorPresentation?
    }

    /// 4 輪車輪速および左右・前後輪速度差の拡張診断表示セクションです。
    nonisolated struct WheelSpeedsSection: Equatable, Sendable {
        /// いずれか 1 輪以上にデータが存在し表示すべきかを示します（全輪 0 件時は `false`）。
        let isVisible: Bool
        /// セクション見出しのローカライズキーです。
        let titleKey: String
        /// 全 4 輪および速度差で統一された単位表記（`"km/h"`）です。
        let unifiedUnit: String
        /// 前左輪（FL）表示項目です。
        let frontLeft: WheelSpeedCornerItem
        /// 前右輪（FR）表示項目です。
        let frontRight: WheelSpeedCornerItem
        /// 後左輪（RL）表示項目です。
        let rearLeft: WheelSpeedCornerItem
        /// 後右輪（RR）表示項目です。
        let rearRight: WheelSpeedCornerItem
        /// 左右輪速度差表示セクションです（結合 0 件時は `isVisible == false`）。
        let leftRightDifference: ContinuousMetricSection
        /// 前後輪速度差表示セクションです（結合 0 件時は `isVisible == false`）。
        let frontRearDifference: ContinuousMetricSection

        /// FL / FR / RL / RR の順序付き 4 輪項目配列です。
        var corners: [WheelSpeedCornerItem] {
            [frontLeft, frontRight, rearLeft, rearRight]
        }
    }

    /// 解析対象セッション件数です。
    let analyzedSessionCount: Int
    /// シャシー拡張診断セクション全体を表示すべきかを示します（全指標 0 件時は `false`）。
    let isVisible: Bool
    /// セクション全体見出しのローカライズキーです。
    let sectionTitleKey: String
    /// ステアリング舵角セクションです。
    let steeringSection: SteeringSection
    /// ブレーキスイッチセクションです。
    let brakeSwitchSection: BrakeSwitchSection
    /// ブレーキ油圧セクションです。
    let brakePressureSection: ContinuousMetricSection
    /// 4 輪車輪速・左右/前後速度差セクションです。
    let wheelSpeedsSection: WheelSpeedsSection
    /// 横加速度（横 G）セクションです。
    let lateralAccelerationSection: ContinuousMetricSection
    /// 前後加速度（前後 G）セクションです。
    let longitudinalAccelerationSection: ContinuousMetricSection
    /// ヨーレートセクションです。
    let yawRateSection: ContinuousMetricSection

    /// `AnalysisWorkspaceSnapshot` から走行・シャシー Tier 1 拡張表示データを構築します。
    ///
    /// 責務: スナップショット内のシャシー拡張結果と解決済み PID 定義を渡し、表示用プレゼンテーションモデルを生成します。
    static func build(from snapshot: AnalysisWorkspaceSnapshot) -> DrivingExtendedAnalysisPresentation {
        build(
            from: snapshot.extendedDiagnostics.drivingChassisDynamics,
            definitions: snapshot.resolvedDefinitions
        )
    }

    /// `DrivingChassisDynamicsResult` から走行・シャシー Tier 1 拡張表示データを構築します。
    ///
    /// 責務: データ 0 件項目を `isVisible == false`・欠測値 `"--"` とし、4 輪車輪速単位 `"km/h"` 統一と `ⓘ` 根拠を構築します。
    static func build(
        from result: DrivingChassisDynamicsResult,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> DrivingExtendedAnalysisPresentation {
        let steering = buildSteeringSection(result.steeringAngle, definitions: definitions)
        let brakeSwitch = buildBrakeSwitchSection(result.brakeSwitch, definitions: definitions)
        let brakePressure = buildContinuousSection(
            result.brakePressure,
            titleKey: "analysis.driving.chassis.brake_pressure.evidence.title",
            fallbackUnit: CanonicalMetricUnit.kilopascals,
            fractionDigits: 1,
            definitions: definitions
        )
        let wheelSpeeds = buildWheelSpeedsSection(result.wheelSpeeds, definitions: definitions)
        let lateralG = buildContinuousSection(
            result.lateralAcceleration,
            titleKey: "analysis.driving.chassis.lateral_acceleration.evidence.title",
            fallbackUnit: CanonicalMetricUnit.metersPerSecondSquared,
            fractionDigits: 2,
            definitions: definitions
        )
        let longitudinalG = buildContinuousSection(
            result.longitudinalAcceleration,
            titleKey: "analysis.driving.chassis.longitudinal_acceleration.evidence.title",
            fallbackUnit: CanonicalMetricUnit.metersPerSecondSquared,
            fractionDigits: 2,
            definitions: definitions
        )
        let yawRate = buildContinuousSection(
            result.yawRate,
            titleKey: "analysis.driving.chassis.yaw_rate.evidence.title",
            fallbackUnit: CanonicalMetricUnit.degreesPerSecond,
            fractionDigits: 1,
            definitions: definitions
        )
        let isVisible = steering.isVisible
            || brakeSwitch.isVisible
            || brakePressure.isVisible
            || wheelSpeeds.isVisible
            || lateralG.isVisible
            || longitudinalG.isVisible
            || yawRate.isVisible

        return DrivingExtendedAnalysisPresentation(
            analyzedSessionCount: max(0, result.analyzedSessionCount),
            isVisible: isVisible,
            sectionTitleKey: "analysis.phase4.driving.chassis.section.title",
            steeringSection: steering,
            brakeSwitchSection: brakeSwitch,
            brakePressureSection: brakePressure,
            wheelSpeedsSection: wheelSpeeds,
            lateralAccelerationSection: lateralG,
            longitudinalAccelerationSection: longitudinalG,
            yawRateSection: yawRate
        )
    }

    /// 安全表現検証（`SessionAnalysisSafetyValidator`）対象となるインスペクター文言を収集します。
    ///
    /// 責務: 保持する全セクションの `ⓘ` 根拠文言をテスト検証用に一括返却します。
    func collectValidationTexts() -> [String] {
        let inspectors: [AnalysisCalculationInspectorPresentation?] = [
            steeringSection.inspector,
            brakeSwitchSection.inspector,
            brakePressureSection.inspector,
            wheelSpeedsSection.frontLeft.inspector,
            wheelSpeedsSection.frontRight.inspector,
            wheelSpeedsSection.rearLeft.inspector,
            wheelSpeedsSection.rearRight.inspector,
            wheelSpeedsSection.leftRightDifference.inspector,
            wheelSpeedsSection.frontRearDifference.inspector,
            lateralAccelerationSection.inspector,
            longitudinalAccelerationSection.inspector,
            yawRateSection.inspector
        ]
        return inspectors.compactMap { $0 }.flatMap { $0.collectValidationTexts() }
    }

    /// ステアリング舵角表示セクションを構築します。
    ///
    /// 責務: サンプル 0 件時は `isVisible == false`・全数値 `"--"` とし、観測時は左右最大操舵角と `ⓘ` 根拠を整形します。
    private static func buildSteeringSection(
        _ summary: DrivingChassisDynamicsResult.SteeringSummary?,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> SteeringSection {
        let titleKey = "analysis.driving.chassis.steering_angle.evidence.title"
        guard let summary, summary.sampleCount > 0 else {
            return SteeringSection(
                isVisible: false, titleKey: titleKey, unit: CanonicalMetricUnit.degrees,
                sampleCount: 0, sampleCountText: "0", minAngleText: "--", medianAngleText: "--",
                p95AngleText: "--", maxAngleText: "--", latestAngleText: "--",
                maxLeftAngleText: "--", maxRightAngleText: "--", maxAbsoluteAngleText: "--", inspector: nil
            )
        }
        let stats = summary.statistics
        let unit = resolvedUnit(stats.unit, fallback: CanonicalMetricUnit.degrees)
        return SteeringSection(
            isVisible: true,
            titleKey: titleKey,
            unit: unit,
            sampleCount: summary.sampleCount,
            sampleCountText: "\(summary.sampleCount)",
            minAngleText: AnalysisMetricFormatter.unitTextOrDash(stats.minValue, unit: unit, fractionDigits: 1),
            medianAngleText: AnalysisMetricFormatter.unitTextOrDash(stats.medianValue, unit: unit, fractionDigits: 1),
            p95AngleText: AnalysisMetricFormatter.unitTextOrDash(stats.p95Value, unit: unit, fractionDigits: 1),
            maxAngleText: AnalysisMetricFormatter.unitTextOrDash(stats.maxValue, unit: unit, fractionDigits: 1),
            latestAngleText: AnalysisMetricFormatter.unitTextOrDash(stats.latestValue, unit: unit, fractionDigits: 1),
            maxLeftAngleText: AnalysisMetricFormatter.unitTextOrDash(summary.maxLeftAngleDegrees, unit: unit, fractionDigits: 1),
            maxRightAngleText: AnalysisMetricFormatter.unitTextOrDash(summary.maxRightAngleDegrees, unit: unit, fractionDigits: 1),
            maxAbsoluteAngleText: AnalysisMetricFormatter.unitTextOrDash(summary.maxAbsoluteAngleDegrees, unit: unit, fractionDigits: 1),
            inspector: AnalysisCalculationInspectorPresentation.build(from: stats.evidence, definitions: definitions)
        )
    }

    /// ブレーキスイッチ表示セクションを構築します。
    ///
    /// 責務: サンプル 0 件時は `isVisible == false`・全数値 `"--"` とし、観測時は ON 回数・ON 秒数・割合・根拠を整形します。
    private static func buildBrakeSwitchSection(
        _ summary: DrivingChassisDynamicsResult.BrakeSwitchSummary?,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> BrakeSwitchSection {
        let titleKey = "analysis.driving.chassis.brake_switch.evidence.title"
        guard let summary, summary.sampleCount > 0 else {
            return BrakeSwitchSection(
                isVisible: false, titleKey: titleKey, sampleCount: 0, sampleCountText: "0",
                onSampleCount: 0, onEventCount: 0, onEventCountText: "--", onSampleRatio: nil,
                onRatioPercentText: "--", onTotalSeconds: nil, onTotalSecondsText: "--",
                onTotalDurationText: "--", totalObservedSecondsText: "--", totalObservedDurationText: "--",
                medianGapSeconds: nil, medianGapText: "--", inspector: nil
            )
        }
        return BrakeSwitchSection(
            isVisible: true,
            titleKey: titleKey,
            sampleCount: summary.sampleCount,
            sampleCountText: "\(summary.sampleCount)",
            onSampleCount: summary.onSampleCount,
            onEventCount: summary.onEventCount,
            onEventCountText: "\(summary.onEventCount)",
            onSampleRatio: summary.onSampleRatio,
            onRatioPercentText: AnalysisMetricFormatter.percentText(summary.onSampleRatio, fractionDigits: 1),
            onTotalSeconds: summary.onTotalSeconds,
            onTotalSecondsText: AnalysisMetricFormatter.unitTextOrDash(summary.onTotalSeconds, unit: "s", fractionDigits: 1),
            onTotalDurationText: AnalysisMetricFormatter.durationText(summary.onTotalSeconds),
            totalObservedSecondsText: AnalysisMetricFormatter.unitTextOrDash(summary.totalObservedSeconds, unit: "s", fractionDigits: 1),
            totalObservedDurationText: AnalysisMetricFormatter.durationText(summary.totalObservedSeconds),
            medianGapSeconds: summary.medianGapSeconds,
            medianGapText: formatMedianGap(summary.medianGapSeconds),
            inspector: AnalysisCalculationInspectorPresentation.build(from: summary.evidence, definitions: definitions)
        )
    }

    /// 4 輪車輪速・左右/前後速度差セクションを構築します。
    ///
    /// 責務: 全 4 輪の単位表記を `"km/h"` に統一し、欠測輪・結合 0 件差分を `"--"` として返却します。
    private static func buildWheelSpeedsSection(
        _ summary: DrivingChassisDynamicsResult.WheelSpeedsSummary?,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> WheelSpeedsSection {
        let unifiedUnit = CanonicalMetricUnit.kilometersPerHour
        let frontLeft = buildWheelCorner(
            .frontLeft, titleKey: "analysis.phase4.driving.chassis.wheel.fl",
            summary: summary?.frontLeft, unifiedUnit: unifiedUnit, definitions: definitions
        )
        let frontRight = buildWheelCorner(
            .frontRight, titleKey: "analysis.phase4.driving.chassis.wheel.fr",
            summary: summary?.frontRight, unifiedUnit: unifiedUnit, definitions: definitions
        )
        let rearLeft = buildWheelCorner(
            .rearLeft, titleKey: "analysis.phase4.driving.chassis.wheel.rl",
            summary: summary?.rearLeft, unifiedUnit: unifiedUnit, definitions: definitions
        )
        let rearRight = buildWheelCorner(
            .rearRight, titleKey: "analysis.phase4.driving.chassis.wheel.rr",
            summary: summary?.rearRight, unifiedUnit: unifiedUnit, definitions: definitions
        )
        let leftRightDiff = buildContinuousSection(
            summary?.leftRightDifference,
            titleKey: "analysis.driving.chassis.wheel_speed_lr_diff.evidence.title",
            fallbackUnit: unifiedUnit,
            overrideUnit: unifiedUnit,
            fractionDigits: 1,
            definitions: definitions
        )
        let frontRearDiff = buildContinuousSection(
            summary?.frontRearDifference,
            titleKey: "analysis.driving.chassis.wheel_speed_fr_diff.evidence.title",
            fallbackUnit: unifiedUnit,
            overrideUnit: unifiedUnit,
            fractionDigits: 1,
            definitions: definitions
        )
        let hasAnyCorner = frontLeft.hasData || frontRight.hasData || rearLeft.hasData || rearRight.hasData
        return WheelSpeedsSection(
            isVisible: hasAnyCorner,
            titleKey: "analysis.phase4.driving.wheel_speeds.section.title",
            unifiedUnit: unifiedUnit,
            frontLeft: frontLeft,
            frontRight: frontRight,
            rearLeft: rearLeft,
            rearRight: rearRight,
            leftRightDifference: leftRightDiff,
            frontRearDifference: frontRearDiff
        )
    }

    /// 4 輪車輪速の単一輪項目を構築します。
    ///
    /// 責務: 常に `"km/h"` 統一単位を割り当て、欠測時は `hasData == false` かつ全数値 `"--"` とします。
    private static func buildWheelCorner(
        _ corner: WheelSpeedCornerItem.Corner,
        titleKey: String,
        summary: DrivingChassisDynamicsResult.MetricSummary?,
        unifiedUnit: String,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> WheelSpeedCornerItem {
        guard let summary, summary.sampleCount > 0 else {
            return WheelSpeedCornerItem(
                id: corner, titleKey: titleKey, hasData: false, unit: unifiedUnit,
                sampleCount: 0, sampleCountText: "0", minText: "--", medianText: "--",
                p95Text: "--", maxText: "--", latestText: "--", inspector: nil
            )
        }
        return WheelSpeedCornerItem(
            id: corner,
            titleKey: titleKey,
            hasData: true,
            unit: unifiedUnit,
            sampleCount: summary.sampleCount,
            sampleCountText: "\(summary.sampleCount)",
            minText: AnalysisMetricFormatter.unitTextOrDash(summary.minValue, unit: unifiedUnit, fractionDigits: 1),
            medianText: AnalysisMetricFormatter.unitTextOrDash(summary.medianValue, unit: unifiedUnit, fractionDigits: 1),
            p95Text: AnalysisMetricFormatter.unitTextOrDash(summary.p95Value, unit: unifiedUnit, fractionDigits: 1),
            maxText: AnalysisMetricFormatter.unitTextOrDash(summary.maxValue, unit: unifiedUnit, fractionDigits: 1),
            latestText: AnalysisMetricFormatter.unitTextOrDash(summary.latestValue, unit: unifiedUnit, fractionDigits: 1),
            inspector: AnalysisCalculationInspectorPresentation.build(from: summary.evidence, definitions: definitions)
        )
    }

    /// 連続値指標の表示セクションを構築します。
    ///
    /// 責務: 0 件または `nil` を `isVisible == false`・全数値 `"--"` として返し、観測時は最小・中央・p95・最大・最新・`ⓘ` を整形します。
    private static func buildContinuousSection(
        _ summary: DrivingChassisDynamicsResult.MetricSummary?,
        titleKey: String,
        fallbackUnit: String,
        overrideUnit: String? = nil,
        fractionDigits: Int,
        definitions: [OBDPIDRequest: OBDPIDDefinition]
    ) -> ContinuousMetricSection {
        let defaultUnit = overrideUnit ?? fallbackUnit
        guard let summary, summary.sampleCount > 0 else {
            return ContinuousMetricSection(
                isVisible: false, titleKey: titleKey, unit: defaultUnit,
                sampleCount: 0, sampleCountText: "0", minText: "--", medianText: "--",
                p95Text: "--", maxText: "--", latestText: "--", inspector: nil
            )
        }
        let unit = overrideUnit ?? resolvedUnit(summary.unit, fallback: fallbackUnit)
        return ContinuousMetricSection(
            isVisible: true,
            titleKey: titleKey,
            unit: unit,
            sampleCount: summary.sampleCount,
            sampleCountText: "\(summary.sampleCount)",
            minText: AnalysisMetricFormatter.unitTextOrDash(summary.minValue, unit: unit, fractionDigits: fractionDigits),
            medianText: AnalysisMetricFormatter.unitTextOrDash(summary.medianValue, unit: unit, fractionDigits: fractionDigits),
            p95Text: AnalysisMetricFormatter.unitTextOrDash(summary.p95Value, unit: unit, fractionDigits: fractionDigits),
            maxText: AnalysisMetricFormatter.unitTextOrDash(summary.maxValue, unit: unit, fractionDigits: fractionDigits),
            latestText: AnalysisMetricFormatter.unitTextOrDash(summary.latestValue, unit: unit, fractionDigits: fractionDigits),
            inspector: AnalysisCalculationInspectorPresentation.build(from: summary.evidence, definitions: definitions)
        )
    }

    /// 実測中央サンプリング間隔を精度統一された文字列へ整形します。
    ///
    /// 責務: `nil`・負値・非有限時は `"--"`、10 秒未満は小数 2 桁、60 秒未満は小数 1 桁、60 秒以上は継続時間表記を返します。
    private static func formatMedianGap(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return "--" }
        if seconds < 10.0 {
            return "\(AnalysisMetricFormatter.fixedDecimal(seconds, fractionDigits: 2)) s"
        }
        if seconds < 60.0 {
            return "\(AnalysisMetricFormatter.fixedDecimal(seconds, fractionDigits: 1)) s"
        }
        return AnalysisMetricFormatter.durationText(seconds)
    }

    /// 空白除去後の有効単位またはフォールバック単位を返します。
    ///
    /// 責務: 空文字単位を安全なカタログ既定単位へ補完します。
    private static func resolvedUnit(_ rawUnit: String, fallback: String) -> String {
        let trimmed = rawUnit.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}
