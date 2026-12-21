import Foundation
import ZD8Domain

/// 生 GPS 座標や地名を一切含まない、気象・環境条件の安全な数値要約です。
nonisolated struct NarrativeEnvironmentHeadline: Equatable, Sendable {
    /// 有効外気温の平均値（°C）です。
    let averageTemperatureCelsius: Double?
    /// 降雨が観測されたかを示します。
    let hasRain: Bool
    /// 最大風速（m/s）です。
    let maxWindSpeedMetersPerSecond: Double?
    /// 環境スナップショットが利用可能だったセッション数です（車両横断要約時に使用）。
    let availableSessionCount: Int?

    /// 数値のみの環境要約を生成します。
    ///
    /// 責務: 位置情報・地名を含まない気温・降雨・風速の要約値を保持します。
    init(
        averageTemperatureCelsius: Double? = nil,
        hasRain: Bool = false,
        maxWindSpeedMetersPerSecond: Double? = nil,
        availableSessionCount: Int? = nil
    ) {
        self.averageTemperatureCelsius = averageTemperatureCelsius
        self.hasRain = hasRain
        self.maxWindSpeedMetersPerSecond = maxWindSpeedMetersPerSecond
        self.availableSessionCount = availableSessionCount
    }

    /// 単一セッションの安全環境要約から変換して生成します。
    ///
    /// 責務: Layer 1 の `SessionTelemetryEnvironmentSummary` から数値環境見出しを構築します。
    /// - Parameter summary: ドメイン層の環境要約。
    init(summary: SessionTelemetryEnvironmentSummary) {
        self.init(
            averageTemperatureCelsius: summary.averageTemperatureCelsius,
            hasRain: summary.hasRain,
            maxWindSpeedMetersPerSecond: summary.maxWindSpeedMetersPerSecond,
            availableSessionCount: nil
        )
    }

    /// 車両総括の環境集計メタから変換して生成します。
    ///
    /// 責務: 複数セッションの環境集計から 1〜2 行要約用の数値見出しを構築します。
    /// - Parameter aggregate: 車両総括の環境集計メタ。
    init(aggregate: VehiclePerformanceProfile.EnvironmentAggregate) {
        self.init(
            averageTemperatureCelsius: aggregate.averageTemperatureCelsius,
            hasRain: aggregate.rainySessionCount > 0,
            maxWindSpeedMetersPerSecond: aggregate.maxWindSpeedMetersPerSecond,
            availableSessionCount: aggregate.availableSnapshotSessionCount
        )
    }
}
