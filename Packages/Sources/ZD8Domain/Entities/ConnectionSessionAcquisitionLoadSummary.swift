import Foundation

/// セッション終了後に実測取得レートと高負荷寄与の有無を保持するローカル振り返り要約です。
nonisolated public struct ConnectionSessionAcquisitionLoadSummary: Sendable, Equatable, Hashable, Codable {
    /// 完了バッチ群から集計した有効計測経過時間（秒）です。
    public let validElapsedSeconds: Double
    /// 正常完了した取得バッチ件数です。
    public let completedBatchCount: Int
    /// 完了バッチ1周回あたりの平均所要時間（秒）です。標本0件時は `nil` です。
    public let averageRoundDurationSeconds: Double?
    /// 高頻度（`.high`）PIDを含むセッションでの実測更新レート（Hz）です。`.high` 0件時は `nil` です。
    public let effectiveStandardHighRateHz: Double?
    /// 取得対象に拡張CANヘッダー付きPIDが含まれていたかを示します。
    public let hasExtendedHeaderPID: Bool
    /// セッション中の有効収集PID総数です。
    public let activePIDCount: Int
    /// セッション中の高頻度（`.high`）PID件数です。
    public let highFrequencyPIDCount: Int
    /// 誤報防止4条件をすべて満たし、実測レート低下・高負荷と判定されたかを示します。
    public let isRateDegradedOrHighLoad: Bool
    /// Rawログからの事後推定によって算出されたサマリーかを示します。
    public let isEstimatedFromRawLogs: Bool

    /// 符号化・復号に使用するJSONキーです。
    private enum CodingKeys: String, CodingKey {
        case validElapsedSeconds
        case completedBatchCount
        case averageRoundDurationSeconds
        case effectiveStandardHighRateHz
        case hasExtendedHeaderPID
        case activePIDCount
        case highFrequencyPIDCount
        case isRateDegradedOrHighLoad
        case isEstimatedFromRawLogs
    }

    /// 取得負荷サマリーを生成します。
    ///
    /// 責務: 実測取得レート指標と誤報防止判定結果を不変値として保持します。
    /// - Parameters:
    ///   - validElapsedSeconds: 完了バッチ群の有効経過時間（秒）。
    ///   - completedBatchCount: 完了バッチ件数。
    ///   - averageRoundDurationSeconds: 1周回あたりの平均時間（秒）。
    ///   - effectiveStandardHighRateHz: 実測高頻度更新レート（Hz）。
    ///   - hasExtendedHeaderPID: 拡張ヘッダー付きPIDの有無。
    ///   - activePIDCount: 有効収集PID総数。
    ///   - highFrequencyPIDCount: 高頻度PID件数。
    ///   - isRateDegradedOrHighLoad: 実測レート低下・高負荷判定フラグ。
    ///   - isEstimatedFromRawLogs: Rawログからの事後推定サマリーかどうか。
    public init(
        validElapsedSeconds: Double,
        completedBatchCount: Int,
        averageRoundDurationSeconds: Double?,
        effectiveStandardHighRateHz: Double?,
        hasExtendedHeaderPID: Bool,
        activePIDCount: Int,
        highFrequencyPIDCount: Int,
        isRateDegradedOrHighLoad: Bool,
        isEstimatedFromRawLogs: Bool = false
    ) {
        self.validElapsedSeconds = validElapsedSeconds
        self.completedBatchCount = completedBatchCount
        self.averageRoundDurationSeconds = averageRoundDurationSeconds
        self.effectiveStandardHighRateHz = effectiveStandardHighRateHz
        self.hasExtendedHeaderPID = hasExtendedHeaderPID
        self.activePIDCount = activePIDCount
        self.highFrequencyPIDCount = highFrequencyPIDCount
        self.isRateDegradedOrHighLoad = isRateDegradedOrHighLoad
        self.isEstimatedFromRawLogs = isEstimatedFromRawLogs
    }

    /// 旧JSON（`isEstimatedFromRawLogs` キー欠落）との後方互換性を保って復号します。
    ///
    /// 責務: `isEstimatedFromRawLogs` 欠落時は `false` として補完し、既定の負荷サマリーと同一型へ復号します。
    /// - Parameter decoder: 復号元のデコーダ。
    /// - Throws: 必須キー欠落または型不一致の場合の `DecodingError`。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        validElapsedSeconds = try container.decode(Double.self, forKey: .validElapsedSeconds)
        completedBatchCount = try container.decode(Int.self, forKey: .completedBatchCount)
        averageRoundDurationSeconds = try container.decodeIfPresent(Double.self, forKey: .averageRoundDurationSeconds)
        effectiveStandardHighRateHz = try container.decodeIfPresent(Double.self, forKey: .effectiveStandardHighRateHz)
        hasExtendedHeaderPID = try container.decode(Bool.self, forKey: .hasExtendedHeaderPID)
        activePIDCount = try container.decode(Int.self, forKey: .activePIDCount)
        highFrequencyPIDCount = try container.decode(Int.self, forKey: .highFrequencyPIDCount)
        isRateDegradedOrHighLoad = try container.decode(Bool.self, forKey: .isRateDegradedOrHighLoad)
        isEstimatedFromRawLogs = try container.decodeIfPresent(Bool.self, forKey: .isEstimatedFromRawLogs) ?? false
    }
}
