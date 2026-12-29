/// Service 02（フリーズフレーム）の数値化済み計測値と PID ごとの取得状態を集約したスナップショットです。
nonisolated public struct FreezeFrameSnapshot: Equatable, Hashable, Codable, Sendable {
    /// 取得対象のフリーズフレーム番号です（OBD-II 標準では `0x00`）。
    public let frameNumber: UInt8
    /// `02 02 00` からデコードされたトリガー故障コードです（未取得または `0x0000` 時は `nil`）。
    public let triggerDTCCode: String?
    /// 数値化に成功したフリーズフレーム計測値の一覧です。
    public let readings: [FreezeFrameReading]
    /// 要求した各 PID 番号に対する数値化後またはエラー分類ステータスです。
    public let statusByPID: [UInt8: FreezeFramePIDStatus]
    /// `NO DATA`・タイムアウト・否定応答・変換失敗などで計測値を得られなかった PID 数です。
    public let unreceivedCount: Int
    /// 割り込み時間予算または連続タイムアウト上限により収集を途中打ち切りしたかどうかです。
    public let timedOutBudgetExceeded: Bool
    /// 収集過程でタイムアウト以外の通信トランスポート障害が発生したかどうかです。
    public let hadTransportError: Bool

    /// 表示用のフリーズフレーム集約スナップショットを生成します。
    ///
    /// 責務: 数値化済み計測値群と PID 別ステータス・未取得件数・打ち切り状態を UI 表示向け不変値へ固定します。
    /// - Parameters:
    ///   - frameNumber: フリーズフレーム番号（既定は `0x00`）。
    ///   - triggerDTCCode: トリガー DTC 文字列（未取得時は `nil`）。
    ///   - readings: 数値化に成功した計測値一覧。
    ///   - statusByPID: PID 番号をキーとした状態分類マップ。
    ///   - unreceivedCount: 数値化できなかった PID 件数。
    ///   - timedOutBudgetExceeded: 時間予算または連続タイムアウトで打ち切った場合は `true`。
    ///   - hadTransportError: トランスポート障害が発生した場合は `true`。
    public init(
        frameNumber: UInt8 = 0x00,
        triggerDTCCode: String? = nil,
        readings: [FreezeFrameReading],
        statusByPID: [UInt8: FreezeFramePIDStatus],
        unreceivedCount: Int,
        timedOutBudgetExceeded: Bool = false,
        hadTransportError: Bool = false
    ) {
        self.frameNumber = frameNumber
        self.triggerDTCCode = triggerDTCCode
        self.readings = readings
        self.statusByPID = statusByPID
        self.unreceivedCount = unreceivedCount
        self.timedOutBudgetExceeded = timedOutBudgetExceeded
        self.hadTransportError = hadTransportError
    }
}
