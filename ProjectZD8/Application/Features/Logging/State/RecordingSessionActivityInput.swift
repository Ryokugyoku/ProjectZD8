import Foundation
import ZD8Domain

/// 常時表示(Live Activity)の構築と制御に使う、Loggingのセッション正本とテレメトリ指標を統合した純粋スナップショットです。
///
/// `LiveTelemetryState` へ直接依存せず、`ConnectionSessionLifecycleModel` の開始/終了時刻・車両情報と
/// テレメトリの表示指標を単一入力へまとめます。
nonisolated struct RecordingSessionActivityInput: Equatable, Sendable {
    /// テレメトリ取得の現在段階です。
    enum Phase: Equatable, Sendable {
        /// 待機中または終了済みです。
        case idle
        /// 対応PIDを探索しています。
        case reading
        /// 応答済みPIDを継続取得しています。
        case loaded
        /// 取得が途切れ、回復または猶予待ちです。
        case paused
        /// 停止処理中です。
        case stopping
        /// 取得に失敗しました。
        case failed
    }

    /// 現在の取得段階です。
    let phase: Phase
    /// PIDごとの最新数値観測です。
    let samples: [OBDPIDSample]
    /// このセッションで受信して数値化できた応答の件数です。
    let receivedResponseCount: Int
    /// 直近の失敗を表すローカライズキーです。
    let failureKey: String?
    /// 一時停止・回復中を表すローカライズキーです。`phase == .paused` の時に参照します。
    let pauseStatusKey: String?
    /// セッションに紐付いている車両IDです。未登録・未確定なら `nil` です。
    let vehicleID: VehicleID?
    /// セッション正本から得られる車両名です。未登録・名称不明なら `nil` です。
    let vehicleName: String?
    /// 接続セッションの正本開始時刻です。セッション未作成時は `nil` です。
    let sessionStartedAt: Date?
    /// 接続セッションの正本終了時刻です。未終了またはセッション未作成時は `nil` です。
    let sessionEndedAt: Date?
    /// テレメトリ取得ループが終了直前に算出したインメモリ取得負荷要約です。
    let acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary?

    /// 取得セッションが継続中(待機・失敗以外)かどうかです。
    var isConnectionActive: Bool {
        phase == .reading || phase == .loaded || phase == .paused || phase == .stopping
    }

    /// 常時表示用の統合入力を生成します。
    ///
    /// 責務: セッション正本の時刻・車両情報とテレメトリの段階・観測指標を1件の不変スナップショットへまとめます。
    /// - Parameters:
    ///   - phase: テレメトリ取得の現在段階。
    ///   - samples: PIDごとの最新数値観測。
    ///   - receivedResponseCount: 受信した応答の件数。
    ///   - failureKey: 失敗・切断理由のローカライズキー。
    ///   - pauseStatusKey: 一時停止・回復中のローカライズキー。
    ///   - vehicleID: セッションの車両ID。
    ///   - vehicleName: セッション正本の車両名。
    ///   - sessionStartedAt: セッション正本の開始時刻。
    ///   - sessionEndedAt: セッション正本の終了時刻。
    ///   - acquisitionLoadSummary: インメモリ集計の取得負荷要約。
    init(
        phase: Phase = .idle,
        samples: [OBDPIDSample] = [],
        receivedResponseCount: Int = 0,
        failureKey: String? = nil,
        pauseStatusKey: String? = nil,
        vehicleID: VehicleID? = nil,
        vehicleName: String? = nil,
        sessionStartedAt: Date? = nil,
        sessionEndedAt: Date? = nil,
        acquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary? = nil
    ) {
        self.phase = phase
        self.samples = samples
        self.receivedResponseCount = receivedResponseCount
        self.failureKey = failureKey
        self.pauseStatusKey = pauseStatusKey
        self.vehicleID = vehicleID
        self.vehicleName = vehicleName
        self.sessionStartedAt = sessionStartedAt
        self.sessionEndedAt = sessionEndedAt
        self.acquisitionLoadSummary = acquisitionLoadSummary
    }
}
