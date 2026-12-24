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

    /// `promptResync` およびチャネル放棄時にヘッダー・フィルタ同期状態をリセットします。
    ///
    /// 責務: `activeTransmitHeader` と `activeReceiveHeader` を `nil` へ戻し、必要なら次回受信フィルタ再同期を要求します。
    mutating func resetForResyncOrAbandon() {
        activeTransmitHeader = nil
        activeReceiveHeader = nil
        if !isReceiveFilterUnsupported, hasAttemptedReceiveFilter {
            receiveFilterState = .unknown
        }
    }

    /// `ATZ` 再初期化またはセッション終了時に全ヘッダー状態を初期化します。
    ///
    /// 責務: 受信フィルタ非対応フラグを含むセッション単位のヘッダー状態を完全初期化します。
    mutating func resetForFullAdapterReset() {
        activeTransmitHeader = nil
        activeReceiveHeader = nil
        receiveFilterState = .cleared
        isReceiveFilterUnsupported = false
        hasAttemptedReceiveFilter = false
    }
}
