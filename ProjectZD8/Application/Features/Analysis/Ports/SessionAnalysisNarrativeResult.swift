import Foundation

/// AI サマリー生成の最終結果を成功値または明示的な非利用理由で表します。
nonisolated enum SessionAnalysisNarrativeResult: Equatable, Sendable {
    /// 安全性検証を通過した AI サマリーが利用可能です。
    case available(SessionAnalysisNarrative)
    /// 非対応環境・設定無効・キャンセル・安全性拒否等により利用不可です。
    case unavailable(SessionAnalysisNarrativeUnavailableReason)
}
