import Foundation

/// セッション内の注目時刻ジャンプに対応する根拠付き観察イベントです。
nonisolated public struct SessionTelemetryHighlightEvent: Codable, Equatable, Identifiable, Sendable {
    /// イベントの注意度区分です。
    nonisolated public enum Severity: String, Codable, Equatable, Sendable {
        /// 通常の記録ピークまたは参考指標です。
        case info
        /// 高温・高負荷・低電圧など特に注目すべきピークです。
        case attentionPeak
    }

    /// 抽出された注目イベントの種別です。
    nonisolated public enum EventKind: String, Codable, Equatable, Sendable {
        /// 冷却水温のピーク到達です。
        case coolantTemperaturePeak
        /// エンジン油温のピーク到達です。
        case oilTemperaturePeak
        /// AT油温のピーク到達です。
        case atfTemperaturePeak
        /// 触媒温度のピーク到達です。
        case catalystTemperaturePeak
        /// エンジン回転数のピーク到達です。
        case engineSpeedPeak
        /// エンジン負荷のピーク到達です。
        case engineLoadPeak
        /// 車速のピーク到達です。
        case vehicleSpeedPeak
        /// ECU電源電圧の最低値低下です。
        case batteryVoltageLow
        /// 吸気温のピーク到達です。
        case intakeAirTemperaturePeak
        /// MIL点灯距離の検出です。
        case milDistanceDetected

        /// イベント種別の表示用ローカライズキーです。
        public var localizationKey: String {
            "analysis.highlight_event.\(rawValue)"
        }
    }

    /// セッション内で一意かつ決定論的なイベントIDです。
    public let id: String
    /// 所属する観察系統です。
    public let system: TelemetryObservationSystem
    /// イベントの種別です。
    public let eventKind: EventKind
    /// 実ログ上の発生時刻です（ワンタップジャンプ先）。
    public let observedAt: Date
    /// 根拠となるPID要求識別子です。
    public let evidenceRequest: OBDPIDRequest
    /// 根拠となる実測数値です。
    public let evidenceValue: Double
    /// 数値の単位です。
    public let unit: String
    /// イベントの注意度です。
    public let severity: Severity

    /// 注目イベントを生成します。
    ///
    /// 責務: 実測時刻と根拠PID・数値を紐付けた決定論的イベントを構築します。
    /// - Parameters:
    ///   - system: 所属する観察系統。
    ///   - eventKind: イベント種別。
    ///   - observedAt: 実測時刻。
    ///   - evidenceRequest: 根拠PID要求。
    ///   - evidenceValue: 根拠数値。
    ///   - unit: 単位。
    ///   - severity: 注意度。
    public init(
        system: TelemetryObservationSystem,
        eventKind: EventKind,
        observedAt: Date,
        evidenceRequest: OBDPIDRequest,
        evidenceValue: Double,
        unit: String,
        severity: Severity
    ) {
        self.id = String(
            format: "%@.%@.%02X.%02X",
            system.rawValue,
            eventKind.rawValue,
            evidenceRequest.service,
            evidenceRequest.pid
        )
        self.system = system
        self.eventKind = eventKind
        self.observedAt = observedAt
        self.evidenceRequest = evidenceRequest
        self.evidenceValue = evidenceValue
        self.unit = unit
        self.severity = severity
    }
}
