import Foundation

/// 単一セッション観察で注目時刻イベントを抽出するためのルール定義とターゲット解決ロジックです。
nonisolated public struct SessionTelemetryHighlightRule: Equatable, Sendable {
    /// 注目ルールが対象指標を特定するための照合ターゲットです。
    nonisolated public enum Target: Equatable, Sendable {
        /// 共通指標キーを主とし、過去ログ向けに任意の後方互換フォールバック要求を指定します。
        case canonicalMetric(String, fallbackRequest: OBDPIDRequest? = nil)
        /// 特定のOBD PID要求を直接指定します。
        case request(OBDPIDRequest)
    }

    /// 抽出対象のターゲットです。
    public let target: Target
    /// 生成する注目イベントの種別です。
    public let eventKind: SessionTelemetryHighlightEvent.EventKind
    /// 最小値をピークとして採用する場合は `true`、最大値を採用する場合は `false` です。
    public let picksMinimum: Bool
    /// `.attentionPeak` として強調するしきい値です。
    public let attentionThreshold: Double
    /// しきい値以上（`>=`）で注意判定する場合は `true`、以下（`<=`）で判定する場合は `false` です。
    public let matchesGreaterOrEqual: Bool

    /// 注目時刻抽出ルールを生成します。
    ///
    /// 責務: 共通指標キーまたは特定PID要求に基づく注目イベント判定ルールを不変値として構築します。
    /// - Parameters:
    ///   - target: 指標照合ターゲット。
    ///   - eventKind: イベント種別。
    ///   - picksMinimum: 最小値側を抽出する場合は `true`。
    ///   - attentionThreshold: 注意ピーク判定しきい値。
    ///   - matchesGreaterOrEqual: しきい値以上で注意とする場合は `true`。
    public init(
        target: Target,
        eventKind: SessionTelemetryHighlightEvent.EventKind,
        picksMinimum: Bool = false,
        attentionThreshold: Double,
        matchesGreaterOrEqual: Bool = true
    ) {
        self.target = target
        self.eventKind = eventKind
        self.picksMinimum = picksMinimum
        self.attentionThreshold = attentionThreshold
        self.matchesGreaterOrEqual = matchesGreaterOrEqual
    }

    /// 既定の単一セッション注目時刻抽出ルール一覧です。
    public static let defaultRules: [SessionTelemetryHighlightRule] = [
        canonicalRule(.engineCoolantTemperature, fallbackService: 0x01, fallbackPID: 0x05, .coolantTemperaturePeak, threshold: 105.0),
        canonicalRule(.engineOilTemperature, fallbackService: 0x01, fallbackPID: 0x5C, .oilTemperaturePeak, threshold: 120.0),
        canonicalRule(.atFluidTemperature, fallbackService: 0x21, fallbackPID: 0x17, .atfTemperaturePeak, threshold: 115.0),
        canonicalRule(.catalystTemperatureB1S1, fallbackService: 0x01, fallbackPID: 0x3C, .catalystTemperaturePeak, threshold: 850.0),
        canonicalRule(.engineSpeed, fallbackService: 0x01, fallbackPID: 0x0C, .engineSpeedPeak, threshold: 6500.0),
        canonicalRule(.calculatedEngineLoad, fallbackService: 0x01, fallbackPID: 0x04, .engineLoadPeak, threshold: 90.0),
        canonicalRule(.vehicleSpeed, fallbackService: 0x01, fallbackPID: 0x0D, .vehicleSpeedPeak, threshold: Double.infinity),
        canonicalRule(
            .batteryVoltage,
            fallbackService: 0x01,
            fallbackPID: 0x42,
            .batteryVoltageLow,
            picksMinimum: true,
            threshold: 11.8,
            greaterOrEqual: false
        ),
        canonicalRule(.intakeAirTemperature, fallbackService: 0x01, fallbackPID: 0x0F, .intakeAirTemperaturePeak, threshold: 55.0),
        canonicalRule(.distanceWithMILOn, fallbackService: 0x01, fallbackPID: 0x21, .milDistanceDetected, threshold: 0.1)
    ]

    /// 観察済み指標配列から本ルールに一致する単一指標を解決します。
    ///
    /// 責務: 共通指標キー一致（標準優先→決定的順）を優先し、未一致時のみ後方互換フォールバック要求へ照合します。
    /// - Parameters:
    ///   - metrics: セッションで集計された指標観察一覧。
    ///   - canonicalKeyByRequest: `OBDPIDRequest` ごとの正規化済み `canonicalMetricKey` 辞書。
    /// - Returns: 一致した指標観察。存在しない場合は `nil`。
    public func resolveMetric(
        in metrics: [SessionTelemetryObservation.MetricObservation],
        canonicalKeyByRequest: [OBDPIDRequest: String]
    ) -> SessionTelemetryObservation.MetricObservation? {
        switch target {
        case .request(let req):
            return metrics.first { $0.request == req }
        case .canonicalMetric(let key, let fallbackRequest):
            let matchedByCanonical = metrics.filter { canonicalKeyByRequest[$0.request] == key }
            if let preferred = matchedByCanonical.min(by: isPreferredMetric(_:_:)) {
                return preferred
            }
            guard let fallbackRequest else { return nil }
            return metrics.first { $0.request == fallbackRequest }
        }
    }

    /// 共通指標キーベースかつフォールバック付きのルールを簡潔に生成します。
    ///
    /// 責務: 16bit DID＋11bit CANヘッダー定義と旧ログ定義の双方を単一ルールへまとめます。
    private static func canonicalRule(
        _ key: CanonicalMetricKey,
        fallbackService: UInt8,
        fallbackPID: UInt16,
        _ eventKind: SessionTelemetryHighlightEvent.EventKind,
        picksMinimum: Bool = false,
        threshold: Double,
        greaterOrEqual: Bool = true
    ) -> SessionTelemetryHighlightRule {
        SessionTelemetryHighlightRule(
            target: .canonicalMetric(
                key.rawValue,
                fallbackRequest: OBDPIDRequest(service: fallbackService, pid: fallbackPID)
            ),
            eventKind: eventKind,
            picksMinimum: picksMinimum,
            attentionThreshold: threshold,
            matchesGreaterOrEqual: greaterOrEqual
        )
    }

    /// 同一 `canonicalMetricKey` 候補が複数存在する場合の決定的優先順を判定します。
    ///
    /// 責務: 標準PID（`service == 0x01 && header == nil`）を優先し、拡張同士は `request` 昇順で選びます。
    private func isPreferredMetric(
        _ lhs: SessionTelemetryObservation.MetricObservation,
        _ rhs: SessionTelemetryObservation.MetricObservation
    ) -> Bool {
        let lhsStandard = lhs.request.service == 0x01 && lhs.request.header == nil
        let rhsStandard = rhs.request.service == 0x01 && rhs.request.header == nil
        if lhsStandard != rhsStandard {
            return lhsStandard
        }
        return (lhs.request.service, lhs.request.pid, lhs.request.header.map(Int.init) ?? -1)
            < (rhs.request.service, rhs.request.pid, rhs.request.header.map(Int.init) ?? -1)
    }
}
