import Foundation
import ZD8Domain

/// セッション詳細画面の取得負荷要約表示状態を保持します。
///
/// 集計・推定済み、ローカルRaw未保持（`.removed`）、失敗、待機中を明確に区別し、
/// View 側が無断ダウンロードや 0 埋め表示・他カードのエラー乗っ取りを起こさないよう支援します。
nonisolated struct ConnectionSessionAcquisitionLoadState: Equatable, Sendable {
    /// 取得負荷要約の読み込み・推定の段階です。
    enum Phase: Equatable, Sendable {
        /// セッション未表示、未終了、またはローカルRaw 0件（`.empty`）など表示対象外です。
        case idle
        /// アカウント識別子の確定を待っています。
        case waitingForAccount
        /// ローカルRawログから取得負荷要約を推定しています。
        case loading
        /// 取得済みの取得負荷要約（実測値またはRawログ推定値）を保持しています。
        case loaded(ConnectionSessionAcquisitionLoadSummary)
        /// ローカルRawログが端末から退避済み（`.removed`）かつ負荷要約未記録のため値を表示できません。
        case unavailableLocalRaw
        /// 取得負荷要約の推定・保存に失敗しました（詳細画面の他カードは維持します）。
        case failed
    }

    /// 表示中のセッションIDです。表示していない時は `nil` です。
    var sessionID: ConnectionSessionID?
    /// 現在の読み込み・推定段階です。
    var phase: Phase

    /// 表示対象セッションIDと読み込み段階を指定して生成します。
    ///
    /// 責務: 詳細画面へ公開する取得負荷要約状態の初期値または遷移後状態を構成します。
    /// - Parameters:
    ///   - sessionID: 対象セッションID。未表示時は `nil`。
    ///   - phase: 現在の表示段階。既定は `.idle`。
    init(sessionID: ConnectionSessionID? = nil, phase: Phase = .idle) {
        self.sessionID = sessionID
        self.phase = phase
    }
}
