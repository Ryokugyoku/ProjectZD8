import Foundation
import ZD8Domain

/// セッション詳細画面の走行KPI表示・遅延集計モデルへの操作です。
nonisolated enum ConnectionSessionDrivingKPIAction: Equatable, Sendable {
    /// サインイン中のアカウント識別子が変わりました（サインアウトでは `nil`）。
    case accountIdentifierChanged(String?)
    /// セッションの詳細が表示されました。
    case sessionShown(ConnectionSession)
    /// セッションの詳細が閉じられました。実行中の遅延集計を取り消します。
    case sessionHidden(ConnectionSessionID)
}
