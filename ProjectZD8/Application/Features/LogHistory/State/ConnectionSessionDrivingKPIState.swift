import Foundation
import ZD8Domain

/// セッション詳細画面の走行KPI表示状態を保持します。
///
/// 集計済み（全指標 `nil` を含む）、ローカルRaw未保持（`.removed`）、失敗、待機中を明確に区別し、
/// View 側が無断ダウンロードや 0 埋め表示・他カードのエラー乗っ取りを起こさないよう支援します。
nonisolated struct ConnectionSessionDrivingKPIState: Equatable, Sendable {
    /// 走行KPIの読み込み・集計の段階です。
    enum Phase: Equatable, Sendable {
        /// セッション未表示、未終了、またはローカルRaw 0件（`.empty`）など表示対象外です。
        case idle
        /// アカウント識別子の確定を待っています。
        case waitingForAccount
        /// ローカルRawログから走行KPIを集計しています。
        case loading
        /// 集計済みの走行KPIを保持しています（4指標すべて `nil` の場合は View 側で非表示とします）。
        case loaded(ConnectionSessionDrivingKPI)
        /// ローカルRawログが端末から退避済み（`.removed`）かつKPI未集計のため値を表示できません。
        case unavailableLocalRaw
        /// 走行KPIの集計・保存に失敗しました（詳細画面の他カードは維持し、KPI領域のみ非表示とします）。
        case failed
    }

    /// 表示中のセッションIDです。表示していない時は `nil` です。
    var sessionID: ConnectionSessionID?
    /// 現在の読み込み・集計段階です。
    var phase: Phase

    /// 表示対象セッションIDと読み込み段階を指定して生成します。
    ///
    /// 責務: 詳細画面へ公開する走行KPI状態の初期値または遷移後状態を構成します。
    /// - Parameters:
    ///   - sessionID: 対象セッションID。未表示時は `nil`。
    ///   - phase: 現在の表示段階。既定は `.idle`。
    init(sessionID: ConnectionSessionID? = nil, phase: Phase = .idle) {
        self.sessionID = sessionID
        self.phase = phase
    }
}
