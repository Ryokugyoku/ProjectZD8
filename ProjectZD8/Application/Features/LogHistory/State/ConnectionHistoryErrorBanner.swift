import Foundation

/// 接続履歴画面に表示する非破壊エラーバナー1件分の純粋表示データです。
struct ConnectionHistoryErrorBanner: Identifiable, Equatable, Sendable {
    /// バナーの意味上の深刻度です。
    enum Kind: Equatable, Sendable {
        /// 再試行や注意喚起を示す警告です。
        case warning
        /// ユーザー操作の失敗を伝えるエラーです。
        case error
    }

    /// バナーの重複排除に用いる安定識別子です。
    enum Identifier: String, Equatable, Hashable, Sendable {
        /// iCloud同期失敗バナーです。
        case syncFailed
        /// ローカルRawキャッシュ削除失敗バナーです。
        case rawRemovalFailed
        /// 期限切れRawログ自動退避失敗バナーです。
        case rawEvictionFailed
    }

    /// バナーに配置するボタン表現です。
    struct ActionButton: Equatable, Sendable {
        /// ボタン文言のローカライズキーです。
        let titleKey: String
        /// ボタン押下時に送出する履歴操作です。
        let action: ConnectionHistoryAction
    }

    /// 重複排除用のバナー識別子です。
    let id: Identifier
    /// バナー種別です。
    let kind: Kind
    /// 表示本文のローカライズキーです。
    let messageKey: String
    /// バナーの主要操作ボタンです。
    let actionButton: ActionButton
    /// 補助的な閉じる操作がある場合に送出する操作です。
    let dismissAction: ConnectionHistoryAction?

    /// 履歴状態から表示すべき非破壊エラーバナーを優先順・重複なしで導出します。
    ///
    /// 責務: iCloud同期失敗・ローカルRaw削除失敗・自動退避失敗の各状態を、画面上部のバナー表示配列へ変換します。
    /// - Parameter state: 現在の接続履歴状態。
    /// - Returns: 優先度順に並んだエラーバナー配列。失敗がない場合は空配列。
    static func banners(in state: ConnectionHistoryState) -> [ConnectionHistoryErrorBanner] {
        var result: [ConnectionHistoryErrorBanner] = []
        if state.syncPhase == .failed {
            result.append(
                ConnectionHistoryErrorBanner(
                    id: .syncFailed,
                    kind: .warning,
                    messageKey: "history.sync.failed.message",
                    actionButton: ActionButton(
                        titleKey: "history.error.retry",
                        action: .refreshRequested
                    ),
                    dismissAction: .syncFailureDismissed
                )
            )
        }
        if let rawRemovalFailureKey = state.rawRemovalFailureKey {
            result.append(
                ConnectionHistoryErrorBanner(
                    id: .rawRemovalFailed,
                    kind: .error,
                    messageKey: rawRemovalFailureKey,
                    actionButton: ActionButton(
                        titleKey: "history.error.dismiss",
                        action: .rawRemovalFailureDismissed
                    ),
                    dismissAction: .rawRemovalFailureDismissed
                )
            )
        }
        if let rawEvictionFailureKey = state.rawEvictionFailureKey {
            result.append(
                ConnectionHistoryErrorBanner(
                    id: .rawEvictionFailed,
                    kind: .warning,
                    messageKey: rawEvictionFailureKey,
                    actionButton: ActionButton(
                        titleKey: "history.error.dismiss",
                        action: .rawEvictionFailureDismissed
                    ),
                    dismissAction: .rawEvictionFailureDismissed
                )
            )
        }
        return result
    }
}
