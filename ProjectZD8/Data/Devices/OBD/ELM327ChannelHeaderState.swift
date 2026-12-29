/// ELM/STN チャネルの送受信CANヘッダーおよび受信フィルタ同期状態を保持します。
nonisolated struct ELM327ChannelHeaderState: Equatable, Sendable {
    /// ハードウェア上の受信フィルタ同期状態です。
    enum ReceiveFilterState: Equatable, Sendable {
        /// フィルタ未適用が保証されている状態（`ATZ` 直後または `ATCRA` 解除済み）です。
        case cleared
        /// 指定した11bit CAN IDへ受信フィルタが設定されている状態です。
        case filtered(UInt16)
        /// 再同期やチャネル放棄により受信フィルタ状態が未確定になった状態です。
        case unknown
    }

    /// 現在ELMへ設定している11bit送信ヘッダーです（未設定・未同期時は `nil`）。
    var activeTransmitHeader: UInt16?
    /// 現在ELMへ設定している11bit受信ヘッダーです（未設定・未同期時は `nil`）。
    var activeReceiveHeader: UInt16?
    /// 現在の受信フィルタ同期状態です。
    var receiveFilterState: ReceiveFilterState = .cleared
    /// `ATCRA` 拒否により受信フィルタを使用せず `ATSH` のみで継続するセッションかどうかです。
    var isReceiveFilterUnsupported = false
    /// 現セッション内で一度でも `ATCRA` 設定を試行したかどうかです。
    var hasAttemptedReceiveFilter = false
    /// 現在の応答ヘッダー表示状態（`ATH1` = `true`、`ATH0` = `false`、未確定 = `nil`）です。
    var isHeadersEnabled: Bool?
    /// 現チャネル上で `ATH1` 有効化を試みた後に `ATH0` 復帰を確認できていないかどうかです。
    var requiresHeadersOffOnResync = false

    /// 既定の初期状態を生成します。
    ///
    /// 責務: `ATZ` 初期化直後のクリーンな送受信ヘッダー状態を構築します。
    init() {}

    /// 送信中の `ATCRA` 試行開始を記録し、タイムアウト時でも再同期対象として追跡できるようにします。
    ///
    /// 責務: `ATCRA` 送信途絶後に残留フィルタを見落とさないよう試行済みフラグを立てます。
    mutating func markReceiveFilterAttempted() {
        hasAttemptedReceiveFilter = true
    }

    /// `ATH1` 有効化試行の開始を記録し、タイムアウトや再同期後も `ATH0` 復帰対象として追跡できるようにします。
    ///
    /// 責務: `ATH1` 送信途絶や復帰失敗後にハードウェア側の応答ヘッダー表示が残留する事態を防ぎます。
    mutating func markHeadersOnAttempted() {
        requiresHeadersOffOnResync = true
    }

    /// `ATH0` 維持が確認された場合に再同期時の `ATH0` 復帰要求を解除します。
    ///
    /// 責務: 元々 `ATH0` で `ATH1` が拒否された場合など、不要な `ATH0` 再送を避けるため追跡を解除します。
    mutating func clearHeadersOnResyncRequirement() {
        requiresHeadersOffOnResync = false
    }

    /// `promptResync` およびチャネル放棄時にヘッダー・フィルタ同期状態をリセットします。
    ///
    /// 責務: `activeTransmitHeader`・`activeReceiveHeader`・`isHeadersEnabled` を `nil` へ戻し、
    /// 必要に応じて受信フィルタおよび `ATH0` 復帰の再同期要求を保持します。
    mutating func resetForResyncOrAbandon() {
        activeTransmitHeader = nil
        activeReceiveHeader = nil
        isHeadersEnabled = nil
        if !isReceiveFilterUnsupported, hasAttemptedReceiveFilter {
            receiveFilterState = .unknown
        }
    }

    /// `ATZ` 再初期化またはセッション終了時に全ヘッダー状態を初期化します。
    ///
    /// 責務: 受信フィルタ非対応フラグおよびヘッダー表示状態・再同期要求を含むセッション単位のヘッダー状態を完全初期化します。
    mutating func resetForFullAdapterReset() {
        activeTransmitHeader = nil
        activeReceiveHeader = nil
        receiveFilterState = .cleared
        isReceiveFilterUnsupported = false
        hasAttemptedReceiveFilter = false
        isHeadersEnabled = nil
        requiresHeadersOffOnResync = false
    }
}
