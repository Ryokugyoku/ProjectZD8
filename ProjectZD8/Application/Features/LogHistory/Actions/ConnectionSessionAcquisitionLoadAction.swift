import Foundation
import ZD8Domain

/// セッション詳細画面の取得負荷要約表示・遅延推定モデルへの操作です。
nonisolated enum ConnectionSessionAcquisitionLoadAction: Equatable, Sendable {
    /// サインイン中のアカウント識別子が変わりました（サインアウトでは `nil`）。
    case accountIdentifierChanged(String?)
    /// セッションの詳細が表示されました。
    case sessionShown(ConnectionSession)
    /// セッションの詳細が閉じられました。実行中の遅延推定を取り消します。
    case sessionHidden(ConnectionSessionID)
}
