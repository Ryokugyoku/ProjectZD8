import Foundation

/// 1 走行セッションに対する気象・走行環境観測の集約ルートです。
///
/// 不変条件として、空でないアカウント識別子・1〜10 件の `sequence` 厳密昇順サンプル・
/// 有限かつ 0 以上の総移動距離を保証します。
nonisolated public struct DrivingEnvironmentSnapshot: Equatable, Sendable, Codable {
    /// 対象の接続セッション識別子。
    public let sessionID: ConnectionSessionID
    /// データを所有するアカウント識別子。
    public let accountIdentifier: String
    /// 気象データを取得・構築した実時刻。
    public let fetchedAt: Date
    /// 適用したサンプリング戦略。
    public let samplingStrategy: DrivingEnvironmentSamplingStrategy
    /// 有効位置サンプルから算出したセッション総移動距離（m）。
    public let totalDistanceMeters: Double
    /// `sequence` 昇順の環境サンプル列（1〜10 件）。
    public let samples: [DrivingEnvironmentSample]

    /// 符号化・復号に使うキーです。
    private enum CodingKeys: String, CodingKey {
        case sessionID
        case accountIdentifier
        case fetchedAt
        case samplingStrategy
        case totalDistanceMeters
        case samples
    }

    /// 不変条件を検証して環境スナップショットを生成します。
    ///
    /// 責務: 空のアカウント識別子・不正な距離・空または上限超過サンプル・連番不整合を拒否します。
    /// - Parameters:
    ///   - sessionID: セッション識別子。
    ///   - accountIdentifier: アカウント識別子。
    ///   - fetchedAt: 取得時刻。
    ///   - samplingStrategy: 適用したサンプリング戦略。
    ///   - totalDistanceMeters: 総移動距離（m）。
    ///   - samples: サンプリング地点ごとの観測サンプル配列（最大 10 件、sequence 昇順）。
    public init?(
        sessionID: ConnectionSessionID,
        accountIdentifier: String,
        fetchedAt: Date,
        samplingStrategy: DrivingEnvironmentSamplingStrategy,
        totalDistanceMeters: Double,
        samples: [DrivingEnvironmentSample]
    ) {
        guard !accountIdentifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              totalDistanceMeters.isFinite,
              totalDistanceMeters >= 0,
              Self.hasValidSamples(samples)
        else { return nil }
        self.sessionID = sessionID
        self.accountIdentifier = accountIdentifier
        self.fetchedAt = fetchedAt
        self.samplingStrategy = samplingStrategy
        self.totalDistanceMeters = totalDistanceMeters
        self.samples = samples
    }

    /// デコーダからスナップショットを復元します。
    ///
    /// 責務: 復号後に不変条件を検証し、不正データの場合はデコード失敗とします。
    /// - Parameter decoder: デコーダ。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let sessionID = try container.decode(ConnectionSessionID.self, forKey: .sessionID)
        let accountIdentifier = try container.decode(String.self, forKey: .accountIdentifier)
        let fetchedAt = try container.decode(Date.self, forKey: .fetchedAt)
        let samplingStrategy = try container.decode(DrivingEnvironmentSamplingStrategy.self, forKey: .samplingStrategy)
        let totalDistanceMeters = try container.decode(Double.self, forKey: .totalDistanceMeters)
        let samples = try container.decode([DrivingEnvironmentSample].self, forKey: .samples)
        guard let validated = Self(
            sessionID: sessionID,
            accountIdentifier: accountIdentifier,
            fetchedAt: fetchedAt,
            samplingStrategy: samplingStrategy,
            totalDistanceMeters: totalDistanceMeters,
            samples: samples
        ) else {
            throw DecodingError.dataCorruptedError(
                forKey: .samples,
                in: container,
                debugDescription: "環境スナップショットの不変条件を満たしていません。"
            )
        }
        self = validated
    }

    /// サンプル配列が 1〜10 件かつ 0 以上の連番昇順かを判定します。
    ///
    /// 責務: スナップショットが保持できるサンプル列の件数と連番順序の妥当性を検証します。
    /// - Parameter samples: 検証対象のサンプル配列。
    /// - Returns: 妥当なら `true`。
    private static func hasValidSamples(_ samples: [DrivingEnvironmentSample]) -> Bool {
        guard let first = samples.first, samples.count <= 10, first.sequence >= 0 else {
            return false
        }
        return zip(samples, samples.dropFirst()).allSatisfy { previous, next in
            previous.sequence < next.sequence
        }
    }
}
