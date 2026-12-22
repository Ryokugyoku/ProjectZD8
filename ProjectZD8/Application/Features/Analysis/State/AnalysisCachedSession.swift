import Foundation
import ZD8Domain

/// セッション単位のデコード済み中間データ・環境要約・位置標高を保持するメモリキャッシュ要素です。
nonisolated struct AnalysisCachedSession: Equatable, Sendable {
    /// 再利用判定用のセッション指紋です。
    let fingerprint: AnalysisSessionFingerprint
    /// 対象接続セッション概要です。
    let session: ConnectionSession
    /// 対象 PID のみ抽出しデコードしたテレメトリサンプル列です。
    let telemetrySamples: [SessionTelemetrySampleInput]
    /// 電装・ヘルス解析用に整列抽出したサンプル列です。
    let electricalSamples: [ElectricalHealthSample]
    /// MIL 点灯後走行距離（`01/21`）のセッション最新値です。
    let milOnDistanceKilometers: Double?
    /// DTC 消去後走行距離（`01/31`）のセッション最新値です。
    let distanceSinceCodesClearedKilometers: Double?
    /// GPS 標高・速度解析用の軽量サンプル列です。
    let elevationSpeedSamples: [SessionElevationSpeedSample]
    /// OBD 外気温（`01/46`）の平均値（°C）です。
    let obdAmbientCelsius: Double?
    /// 走行環境スナップショット原本です（`AnalysisEnvironmentAggregator` 再集計用）。
    let environmentSnapshot: DrivingEnvironmentSnapshot?
    /// WeatherKit 全 8 項目＋OBD 外気温から構築した座標なし環境要約です。
    let environmentSummary: AnalysisEnvironmentSessionSummary?

    /// セッションがローカル Raw ログを保持しており解析計算の対象となるかを示します。
    var hasLocalRawLogs: Bool {
        session.endedAt != nil && session.rawLogSummary.localState == .available
    }
}
