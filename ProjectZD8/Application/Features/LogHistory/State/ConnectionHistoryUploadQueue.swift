import ZD8Domain
/// 個別セッションの iCloud アップロード要求を重複なしで保持する FIFO 待機キューです。
///
/// 実行中のアップロードがある間に届いた後続セッション(複数未終了セッション回復時など)を順番どおりに消化し、
/// 削除やアカウント切替に伴う除外・破棄を純粋な値型として管理します。
struct ConnectionHistoryUploadQueue: Equatable {
    /// 待機中のセッション識別子を先入れ先出し順で保持します。
    private var queuedSessionIDs: [ConnectionSessionID] = []

    /// 待機中のセッションが空かどうかを返します。
    var isEmpty: Bool { queuedSessionIDs.isEmpty }

    /// 待機中のセッション件数を返します。
    var count: Int { queuedSessionIDs.count }

    /// 空のアップロードキューを生成します。
    ///
    /// 責務: 初期状態で待機セッションを持たないキューを作成します。
    init() {}

    /// 指定セッションが現在アップロード中でも待機済みでもない場合のみ末尾へ追加します。
    ///
    /// 責務: 同一セッションの重複登録を防ぎつつ FIFO 待機列へ積みます。
    /// - Parameters:
    ///   - sessionID: 待機列へ追加する接続セッション識別子。
    ///   - currentlyUploadingID: 現在アップロード実行中の接続セッション識別子。
    /// - Returns: 新たにキューへ追加された場合は `true`。重複または実行中一致で積まなかった場合は `false`。
    @discardableResult
    mutating func enqueue(
        _ sessionID: ConnectionSessionID,
        currentlyUploadingID: ConnectionSessionID?
    ) -> Bool {
        guard currentlyUploadingID != sessionID, !queuedSessionIDs.contains(sessionID) else {
            return false
        }
        queuedSessionIDs.append(sessionID)
        return true
    }

    /// 先頭の待機セッションを取り出して返します。
    ///
    /// 責務: FIFO 順で次のアップロード対象識別子を取り出します。
    /// - Returns: 先頭のセッション識別子。空の場合は `nil`。
    mutating func dequeueNext() -> ConnectionSessionID? {
        guard !queuedSessionIDs.isEmpty else { return nil }
        return queuedSessionIDs.removeFirst()
    }

    /// 指定セッションを待機列から除外します。
    ///
    /// 責務: 全端末削除の対象になったセッションが後からアップロードされないように取り除きます。
    /// - Parameter sessionID: 除外する接続セッション識別子。
    mutating func remove(_ sessionID: ConnectionSessionID) {
        queuedSessionIDs.removeAll { $0 == sessionID }
    }

    /// 待機中のセッションをすべて破棄します。
    ///
    /// 責務: アカウント切替や自動アップロード無効化時に古い待機要求を一括消去します。
    mutating func removeAll() {
        queuedSessionIDs.removeAll()
    }
}
