/// 記録セッション終了後の後処理を1回実行した結果です。
///
/// `completed` と `deferredForUnavailableAccount` 以外は次回の実行へ持ち越します
/// (アカウント未解決時はサインアウト状態での無限再予約を防ぐため再予約せず、次のセッション終了または手動アップロードまで持ち越します)。
enum PostSessionProcessingOutcome: Equatable, Sendable {
    /// 実行すべきステップがすべて成功しました。設定によりアップロードを省いた場合も含みます。
    case completed
    /// 記録中のため、残りのステップを呼ばずに持ち越しました。
    case deferredForActiveRecording
    /// アカウントを解決できないため、どのステップも呼ばずに持ち越しました。
    case deferredForUnavailableAccount
    /// 実行期限切れ(キャンセル)のため、残りのステップを呼ばずに中断しました。
    case interruptedByExpiration
    /// 1つ以上のステップが失敗しました。失敗していないステップは実行済みです。
    case stepsFailed(Set<PostSessionProcessingStep>)
}
