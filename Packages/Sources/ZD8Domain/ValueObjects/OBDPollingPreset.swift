/// OBD応答駆動ポーリングにおける非高優先PIDの間引きプリセットです。
///
/// 確定後の周回で `.high` 以外の `.normal` / `.low` PIDをどの頻度・スロット数で照会するかを定義します。
nonisolated public enum OBDPollingPreset: String, CaseIterable, Identifiable, Equatable, Sendable {
    /// 応答速度優先です。4周回に1回だけ非 `.high` PIDを1件照会します。
    case fast = "fast"
    /// バランス（既定）です。2周回に1回だけ非 `.high` PIDを1件照会します。
    case balanced = "balanced"
    /// 網羅優先です。毎周回で非 `.high` PIDを2件照会します。
    case comprehensive = "comprehensive"

    /// 未設定または不正値の場合に使用する既定のポーリングプリセットです。
    public static let standard: OBDPollingPreset = .balanced

    /// 一覧表示とPicker選択識別に使う安定識別子です。
    ///
    /// 責務: プリセットの不変な `rawValue` を一意な識別子として返します。
    public var id: String { rawValue }
}
