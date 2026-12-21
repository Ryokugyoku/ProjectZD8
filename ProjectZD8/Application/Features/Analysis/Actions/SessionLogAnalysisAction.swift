import Foundation
import ZD8Domain

/// セッションRawログ解析の読込範囲をAnalysisへ通知します。
enum SessionLogAnalysisAction: Equatable {
    /// 認証済みアカウントへ解析スコープを切り替えます。
    case accountIdentifierChanged(String?)
    /// 指定セッションの保存済みRawログ解析を要求します。
    case sessionSelected(ConnectionSession)
    /// 確認済みのiCloud Rawログ取得と解析を要求します。
    case downloadConfirmed
    /// iCloud Rawログ取得の確認を取り消します。
    case downloadCancelled
    /// 失敗した解析読込または取得の再試行を要求します。
    case retryRequested
    /// オンデバイス AI サマリーの生成または再試行を要求します。
    case narrativeRequested
    /// 指定セッションの解析表示が閉じられました（遅延離脱による他セッション誤消去を防ぐためIDで照合します）。
    case sessionHidden(ConnectionSessionID)
    /// 現在表示中の解析結果を閉じます。
    case dismissed
}
