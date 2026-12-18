import Foundation

/// 走行環境データが利用できない理由を表す分類です。
nonisolated enum SessionEnvironmentUnavailableReason: String, Equatable, Sendable {
    /// 設定で気象データの自動取得が無効化されている。
    case disabledBySettings
    /// サンプリングに必要な有効位置軌跡が存在しない。
    case noLocationTrack
    /// まだ気象データが取得されていない。
    case notFetchedYet
    /// オフラインまたはプロバイダ／同期エラーにより取得できなかった。
    case offlineOrFailed
    /// ローカル永続化先が利用できない。
    case storageUnavailable
    /// 対象セッションまたは所有アカウントが無効または削除済みである。
    case sessionNotFound
}
