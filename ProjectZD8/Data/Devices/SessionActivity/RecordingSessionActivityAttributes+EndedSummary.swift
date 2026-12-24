import Foundation

/// `RecordingSessionActivityAttributes` の入れ子の値型 `EndedSummary` です。ActivityKit に依存せず、アプリ・Extension・macOS の単体テストで共有します。
extension RecordingSessionActivityAttributes {
    /// 記録終了後の表示に載せる、走行時間(固定値)と各種の最大値です。
    nonisolated struct EndedSummary: Codable, Hashable, Sendable {
        /// 開始から終了までの走行時間(秒)です。
        var drivingSeconds: TimeInterval
        /// 車速(km/h)の最大値です。
        var maximumVehicleSpeed: Metric
        /// エンジン回転数(rpm)の最大値です。
        var maximumEngineSpeed: Metric
        /// スロットル開度(%)の最大値です。
        var maximumThrottlePosition: Metric
        /// 実測レート低下・高負荷時に表示する1行注意のローカライズキーです。条件未成立時は `nil` です。
        var pollingLoadNoticeKey: String?

        /// 符号化キーです。旧ペイロード互換のため `pollingLoadNoticeKey` は任意復号します。
        private enum CodingKeys: String, CodingKey {
            case drivingSeconds
            case maximumVehicleSpeed
            case maximumEngineSpeed
            case maximumThrottlePosition
            case pollingLoadNoticeKey
        }

        /// 終了表示の値から生成します。
        ///
        /// 責務: 走行時間、項目別最大値、任意の負荷振り返り注意キーを保持する `EndedSummary` を構築します。
        /// - Parameters:
        ///   - drivingSeconds: 開始から終了までの走行時間(秒)。
        ///   - maximumVehicleSpeed: 車速の最大値。
        ///   - maximumEngineSpeed: エンジン回転数の最大値。
        ///   - maximumThrottlePosition: スロットル開度の最大値。
        ///   - pollingLoadNoticeKey: 負荷振り返り注意のローカライズキー。不要時は `nil`。
        init(
            drivingSeconds: TimeInterval,
            maximumVehicleSpeed: Metric,
            maximumEngineSpeed: Metric,
            maximumThrottlePosition: Metric,
            pollingLoadNoticeKey: String? = nil
        ) {
            self.drivingSeconds = drivingSeconds
            self.maximumVehicleSpeed = maximumVehicleSpeed
            self.maximumEngineSpeed = maximumEngineSpeed
            self.maximumThrottlePosition = maximumThrottlePosition
            self.pollingLoadNoticeKey = pollingLoadNoticeKey
        }

        /// 旧バージョンのJSONペイロードとの後方互換を保って復号します。
        ///
        /// 責務: `pollingLoadNoticeKey` を持たない旧データからも欠落を `nil` として安全に復号します。
        /// - Parameter decoder: 復号元のデコーダ。
        /// - Throws: 必須項目が欠落・破損している場合のデコードエラー。
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            drivingSeconds = try container.decode(TimeInterval.self, forKey: .drivingSeconds)
            maximumVehicleSpeed = try container.decode(Metric.self, forKey: .maximumVehicleSpeed)
            maximumEngineSpeed = try container.decode(Metric.self, forKey: .maximumEngineSpeed)
            maximumThrottlePosition = try container.decode(Metric.self, forKey: .maximumThrottlePosition)
            pollingLoadNoticeKey = try container.decodeIfPresent(String.self, forKey: .pollingLoadNoticeKey)
        }

        /// 全プロパティを符号化します。
        ///
        /// 責務: 走行時間、最大値、任意の負荷注意キーをエンコードします。
        /// - Parameter encoder: 符号化先のエンコーダ。
        /// - Throws: エンコード失敗時のエラー。
        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(drivingSeconds, forKey: .drivingSeconds)
            try container.encode(maximumVehicleSpeed, forKey: .maximumVehicleSpeed)
            try container.encode(maximumEngineSpeed, forKey: .maximumEngineSpeed)
            try container.encode(maximumThrottlePosition, forKey: .maximumThrottlePosition)
            try container.encodeIfPresent(pollingLoadNoticeKey, forKey: .pollingLoadNoticeKey)
        }
    }
}
