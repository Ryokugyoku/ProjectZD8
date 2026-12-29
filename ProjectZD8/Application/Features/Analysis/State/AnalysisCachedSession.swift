import Foundation
import ZD8Domain

/// セッション単位のデコード済み中間データ・環境要約・位置標高を保持するメモリキャッシュ要素です。
nonisolated struct AnalysisCachedSession: Codable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case fingerprint
        case observedPIDRequests
        case session
        case telemetrySamples
        case electricalSamples
        case milOnDistanceKilometers
        case distanceSinceCodesClearedKilometers
        case elevationSpeedSamples
        case obdAmbientCelsius
        case environmentSnapshot
        case environmentSummary
    }

    /// 再利用判定用のセッション指紋です。
    let fingerprint: AnalysisSessionFingerprint
    /// セッション Raw 内に出現したユニークな `OBDPIDRequest` 集合です（定義変更検知用）。
    let observedPIDRequests: Set<OBDPIDRequest>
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
    /// 3 日退避後（`.removed`）に永続キャッシュまたはメモリキャッシュから事前計算結果を再利用したかを示します。
    var isPrecomputedCacheReused: Bool = false

    /// 既存呼び出し元互換のデフォルト `observedPIDRequests`・`isPrecomputedCacheReused` 付き初期化を提供します。
    ///
    /// 責務: セッション単位の中間解析データを保持します。
    init(
        fingerprint: AnalysisSessionFingerprint,
        observedPIDRequests: Set<OBDPIDRequest> = [],
        session: ConnectionSession,
        telemetrySamples: [SessionTelemetrySampleInput],
        electricalSamples: [ElectricalHealthSample],
        milOnDistanceKilometers: Double?,
        distanceSinceCodesClearedKilometers: Double?,
        elevationSpeedSamples: [SessionElevationSpeedSample],
        obdAmbientCelsius: Double?,
        environmentSnapshot: DrivingEnvironmentSnapshot?,
        environmentSummary: AnalysisEnvironmentSessionSummary?,
        isPrecomputedCacheReused: Bool = false
    ) {
        self.fingerprint = fingerprint
        self.observedPIDRequests = observedPIDRequests
        self.session = session
        self.telemetrySamples = telemetrySamples
        self.electricalSamples = electricalSamples
        self.milOnDistanceKilometers = milOnDistanceKilometers
        self.distanceSinceCodesClearedKilometers = distanceSinceCodesClearedKilometers
        self.elevationSpeedSamples = elevationSpeedSamples
        self.obdAmbientCelsius = obdAmbientCelsius
        self.environmentSnapshot = environmentSnapshot
        self.environmentSummary = environmentSummary
        self.isPrecomputedCacheReused = isPrecomputedCacheReused
    }

    /// セッションがローカル Raw ログを保持しているかを示します。
    var hasLocalRawLogs: Bool {
        session.endedAt != nil && session.rawLogSummary.localState == .available
    }

    /// 解析集計の対象となるデータ（ローカル Raw または退避後再利用済みキャッシュ）を保持するかを示します。
    var hasAnalyzableData: Bool {
        hasLocalRawLogs || (session.endedAt != nil && isPrecomputedCacheReused)
    }

    /// 既存のデコード済み中間データを維持したまま、最新セッション情報と退避再利用フラグを更新した複製を返します。
    ///
    /// 責務: 構築時の指紋を保ちつつ最新の `ConnectionSession` 状態（`.removed` 遷移等）を反映します。
    func reused(
        with updatedSession: ConnectionSession,
        isPrecomputedCacheReused: Bool
    ) -> AnalysisCachedSession {
        AnalysisCachedSession(
            fingerprint: fingerprint,
            observedPIDRequests: observedPIDRequests,
            session: updatedSession,
            telemetrySamples: telemetrySamples,
            electricalSamples: electricalSamples,
            milOnDistanceKilometers: milOnDistanceKilometers,
            distanceSinceCodesClearedKilometers: distanceSinceCodesClearedKilometers,
            elevationSpeedSamples: elevationSpeedSamples,
            obdAmbientCelsius: obdAmbientCelsius,
            environmentSnapshot: environmentSnapshot,
            environmentSummary: environmentSummary,
            isPrecomputedCacheReused: isPrecomputedCacheReused
        )
    }
}
