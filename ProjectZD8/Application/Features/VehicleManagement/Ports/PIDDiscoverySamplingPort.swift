import Foundation
import ZD8Domain

/// ライブ探索の個別選択サンプリング1件分の通信観測結果です。
nonisolated struct PIDDiscoverySamplingObservation: Equatable, Sendable {
    /// 実行した選択サンプリング対象（送信/受信CANヘッダー含む）です。
    let target: PIDDiscoverySamplingTarget
    /// 通信境界で直接確認した構造化観測結果です。
    let outcome: OBDPIDSpecificTransportOutcome

    /// サンプリング観測結果を生成します。
    ///
    /// 責務: 選択サンプリング対象と通信境界の構造化観測結果を1件として対応付けます。
    /// - Parameters:
    ///   - target: 送信した選択サンプリング対象。
    ///   - outcome: 通信境界で確認した構造化観測結果。
    init(target: PIDDiscoverySamplingTarget, outcome: OBDPIDSpecificTransportOutcome) {
        self.target = target
        self.outcome = outcome
    }
}

/// `VehicleManagement` から `LiveTelemetry` や `Data` の具象型へ依存せず個別選択サンプリングを実行する狭いポートです。
protocol PIDDiscoverySamplingPort: Sendable {
    /// 検証済み選択サンプリング計画を1周回分実行し、各対象の構造化観測結果を返します。
    ///
    /// 責務: `0x01`（`0x7DF` 標準経路）と `0x21`/`0x22`（11bit ヘッダー指定経路）を分岐実行し、推測なしの観測列を返します。
    /// - Parameters:
    ///   - plan: 検証・ECU順序整列済みの選択サンプリング計画。
    ///   - endpoint: OBDアダプターの物理終端。
    /// - Returns: 実際に送信開始した対象ごとの入力順観測列。
    /// - Throws: 要求送信前の終端・設定・接続・初期化失敗。
    func sample(
        _ plan: PIDDiscoverySamplingPlan,
        using endpoint: OBDConnectionEndpoint
    ) async throws -> [PIDDiscoverySamplingObservation]

    /// 現在のライブ探索通信セッション資源を終了・解放します。
    ///
    /// 責務: ライブ探索の停止・中断・画面離脱時に接続資源を再利用不能な終了状態へ遷移させます。
    func endSession() async
}
