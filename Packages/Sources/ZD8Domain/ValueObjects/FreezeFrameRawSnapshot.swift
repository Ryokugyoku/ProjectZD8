/// Service 02（フリーズフレーム）から抽出した数値化前の生応答スナップショットです。
nonisolated public struct FreezeFrameRawSnapshot: Equatable, Hashable, Codable, Sendable {
    /// 取得対象のフリーズフレーム番号です（OBD-II 標準では `0x00`）。
    public let frameNumber: UInt8
    /// `02 02 00` からデコードされたトリガー故障コードです（未取得または `0x0000` 時は `nil`）。
    public let triggerDTCCode: String?
    /// 各 PID に対して収集した生応答記録の一覧です。
    public let entries: [FreezeFrameRawReading]
    /// 割り込み時間予算または連続タイムアウト上限により収集を途中打ち切りしたかどうかです。
    public let timedOutBudgetExceeded: Bool
    /// 収集過程でタイムアウト以外の通信トランスポート障害が発生したかどうかです。
    public let hadTransportError: Bool

    /// フリーズフレーム生応答スナップショットを生成します。
    ///
    /// 責務: `Data` 層で抽出した Service 02 の生応答群と打ち切り状態を `Application` 層へ受け渡す不変値へ固定します。
    /// - Parameters:
    ///   - frameNumber: フリーズフレーム番号（既定は `0x00`）。
    ///   - triggerDTCCode: トリガー DTC 文字列（未取得時は `nil`）。
    ///   - entries: PID ごとの生応答一覧。
    ///   - timedOutBudgetExceeded: 時間予算または連続タイムアウトで打ち切った場合は `true`。
    ///   - hadTransportError: トランスポート障害が発生した場合は `true`。
    public init(
        frameNumber: UInt8 = 0x00,
        triggerDTCCode: String? = nil,
        entries: [FreezeFrameRawReading],
        timedOutBudgetExceeded: Bool = false,
        hadTransportError: Bool = false
    ) {
        self.frameNumber = frameNumber
        self.triggerDTCCode = triggerDTCCode
        self.entries = entries
        self.timedOutBudgetExceeded = timedOutBudgetExceeded
        self.hadTransportError = hadTransportError
    }
}
