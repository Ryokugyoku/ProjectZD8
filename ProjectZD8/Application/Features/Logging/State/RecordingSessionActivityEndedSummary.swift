import Foundation

/// 記録終了後の表示に載せる、走行時間(固定値)と各種の最大値です。
nonisolated struct RecordingSessionActivityEndedSummary: Equatable, Codable, Sendable {
    /// 開始から終了までの走行時間(秒)です。0以上です。
    let drivingDuration: TimeInterval
    /// 項目ごとの最大値です。
    let maximums: RecordingSessionActivityMaximums
    /// 実測レート低下・高負荷時に表示する1行注意のローカライズキーです。条件未成立時は `nil` です。
    let pollingLoadNoticeKey: String?

    /// 符号化キーです。旧ペイロード互換のため `pollingLoadNoticeKey` は任意復号します。
    private enum CodingKeys: String, CodingKey {
        case drivingDuration
        case maximums
        case pollingLoadNoticeKey
    }

    /// 開始・終了時刻と最大値から生成します。
    ///
    /// 責務: 走行時間を終了時刻から開始時刻を引いた固定値にし、負の値は0へ丸めます。
    /// - Parameters:
    ///   - startedAt: 記録を開始した時刻。
    ///   - endedAt: 記録が終わった時刻。
    ///   - maximums: 項目ごとの最大値。
    ///   - pollingLoadNoticeKey: 負荷振り返り注意のローカライズキー。不要時は `nil`。
    init(
        startedAt: Date,
        endedAt: Date,
        maximums: RecordingSessionActivityMaximums,
        pollingLoadNoticeKey: String? = nil
    ) {
        drivingDuration = max(0, endedAt.timeIntervalSince(startedAt))
        self.maximums = maximums
        self.pollingLoadNoticeKey = pollingLoadNoticeKey
    }

    /// 旧バージョンのJSONペイロードとの後方互換を保って復号します。
    ///
    /// 責務: `pollingLoadNoticeKey` を持たない旧データからも欠落を `nil` として安全に復号します。
    /// - Parameter decoder: 復号元のデコーダ。
    /// - Throws: 必須項目が欠落・破損している場合のデコードエラー。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        drivingDuration = try container.decode(TimeInterval.self, forKey: .drivingDuration)
        maximums = try container.decode(RecordingSessionActivityMaximums.self, forKey: .maximums)
        pollingLoadNoticeKey = try container.decodeIfPresent(String.self, forKey: .pollingLoadNoticeKey)
    }

    /// 全プロパティを符号化します。
    ///
    /// 責務: 走行時間、最大値、任意の負荷注意キーをエンコードします。
    /// - Parameter encoder: 符号化先のエンコーダ。
    /// - Throws: エンコード失敗時のエラー。
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(drivingDuration, forKey: .drivingDuration)
        try container.encode(maximums, forKey: .maximums)
        try container.encodeIfPresent(pollingLoadNoticeKey, forKey: .pollingLoadNoticeKey)
    }
}
