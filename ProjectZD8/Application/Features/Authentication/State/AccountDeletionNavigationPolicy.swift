/// アカウント削除の進行段階に応じた画面遷移およびシート閉鎖の可否を判定する純粋なポリシーです。
enum AccountDeletionNavigationPolicy {
    /// 現在の削除段階において、別画面・別タブ・ショートカット等への遷移を許可するかを返します。
    ///
    /// 責務: アカウント削除フローの進行中に進行・失敗表示が消滅しないよう、通常状態（`.idle`）のみ遷移を許可します。
    /// - Parameter phase: 現在のアカウント削除段階。
    /// - Returns: `.idle` の場合のみ `true`。それ以外の進行段階では `false`。
    static func allowsDestinationChange(for phase: AccountDeletionPhase) -> Bool {
        phase == .idle
    }

    /// 現在の削除段階において、設定シートの閉鎖および他シートとの排他切替を許可するかを返します。
    ///
    /// 責務: 設定シート上で削除確認や削除処理が進行している間にシートが閉じられるのを防ぐため、`.idle` のみ閉鎖を許可します。
    /// - Parameter phase: 現在のアカウント削除段階。
    /// - Returns: `.idle` の場合のみ `true`。それ以外の進行段階では `false`。
    static func allowsSettingsDismiss(for phase: AccountDeletionPhase) -> Bool {
        phase == .idle
    }

    /// 現在の削除段階において、削除確認シートの対話的閉鎖やキャンセル操作を許可するかを返します。
    ///
    /// 責務: 削除処理の実行中（`.deleting`）のみ確認シートの閉鎖を抑止し、確認中や失敗時はユーザーが閉じられるようにします。
    /// - Parameter phase: 現在のアカウント削除段階。
    /// - Returns: `.deleting` 以外の場合は `true`。`.deleting` の場合のみ `false`。
    static func allowsReviewSheetDismiss(for phase: AccountDeletionPhase) -> Bool {
        phase != .deleting
    }

    /// アカウント削除の確認または実行フローが現在アクティブであるかを返します。
    ///
    /// 責務: 削除フローのオーバーレイ有効状態や遷移ロック対象かを判定するため、`.idle` 以外の段階をアクティブとみなします。
    /// - Parameter phase: 現在のアカウント削除段階。
    /// - Returns: `.idle` 以外の場合は `true`。`.idle` の場合は `false`。
    static func isFlowActive(for phase: AccountDeletionPhase) -> Bool {
        phase != .idle
    }
}
