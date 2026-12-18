import Foundation

/// 画面状態として公開する AI サマリー生成ライフサイクル段階です。
nonisolated enum SessionAnalysisNarrativePhase: Equatable, Sendable {
    /// 未実行またはセッション選択前の初期状態です。
    case idle
    /// オンデバイス生成モデルによる要約生成を実行中です。
    case generating
    /// 生成と安全性検証を通過したサマリーが利用可能です。
    case available(SessionAnalysisNarrative)
    /// 非対応・無効・未準備・キャンセル・失敗により利用不可です。
    case unavailable(SessionAnalysisNarrativeUnavailableReason)
}
