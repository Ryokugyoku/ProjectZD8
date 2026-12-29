/// 接続履歴 alert の本文です。
enum ConnectionHistoryAlertMessage: Equatable, Sendable {
    /// 固定文言です。View 側でキーを `LocalizedStringKey` に包みます。
    case localized(key: String)
    /// Raw件数とバイト数を埋め込む書式付き文言です。
    ///
    /// `ConnectionHistoryRawSummaryMessageFormatter` で文字列化します。
    case rawSummary(formatKey: String, recordCount: Int64, byteCount: Int64)
    /// まとめて削除確認の書式付き文言です。
    case batchDeletion(sessionCount: Int, recordCount: Int64, byteCount: Int64)
    /// まとめて容量解放確認の書式付き文言です。
    case batchRawRemoval(safeCount: Int, warningCount: Int, recordCount: Int64, byteCount: Int64)
    /// まとめて正式データ扱い（停止確認）の書式付き文言です。
    case batchStopReview(sessionCount: Int)
}
