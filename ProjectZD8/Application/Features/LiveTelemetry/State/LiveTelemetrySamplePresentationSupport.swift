import Foundation
import ZD8Domain

/// テレメトリサンプル配列から表示順の整列と優先累積距離の抽出を行う純粋ヘルパーです。
nonisolated enum LiveTelemetrySamplePresentationSupport {
    /// 観測サンプル一覧から表示設定に応じた表示対象を抽出します。
    ///
    /// 責務: `showsExperimentalPIDs == false` 時は `.experimental` サンプルを除外し、`true` 時は全サンプルを返します。
    /// - Parameters:
    ///   - samples: 取得順の PID サンプル一覧。
    ///   - showsExperimentalPIDs: 実験的 PID を表示するかどうか。
    /// - Returns: 表示許可されたサンプル一覧。
    static func visibleSamples(
        from samples: [OBDPIDSample],
        showsExperimentalPIDs: Bool
    ) -> [OBDPIDSample] {
        showsExperimentalPIDs ? samples : samples.filter { $0.verificationStatus != .experimental }
    }

    /// 1件の PID サンプルに適用する5系統カテゴリを3段フォールバックで解決します。
    ///
    /// 責務: `OBDPIDCategoryResolver` により ①カタログ → ②サンプル明示カテゴリ → ③要求識別子の既定系統 の順で分類します。
    /// - Parameter sample: 分類対象の PID サンプル。
    /// - Returns: 解決された5系統カテゴリ。
    static func resolvedCategory(for sample: OBDPIDSample) -> OBDPIDCategory {
        OBDPIDCategoryResolver.resolve(
            canonicalMetricKey: sample.canonicalMetricKey,
            explicitCategory: sample.category,
            request: sample.request
        )
    }

    /// PID 観測一覧から優先順位が最も高い累積距離を抽出します。
    ///
    /// 責務: 1回分の検証済み PID 観測を車種専用距離、A6、PID 31 の優先順で取得元付き累積距離通知へ変換します。
    /// - Parameter samples: 反映した数値化済み PID 観測。受信順に並びます。
    /// - Returns: 優先順位が最も高い累積距離観測。該当 PID が含まれなければ `nil`。
    static func distanceObservation(from samples: [OBDPIDSample]) -> ConnectionSessionDistanceObservation? {
        let verifiedSamples = samples.filter { $0.verificationStatus == .verified }
        if let sample = verifiedSamples.last(where: {
            ($0.canonicalMetricKey == "odometer" && $0.request.service != 0x01)
                || ($0.request.service == 0x21 && $0.request.pid == 0x02)
        }) {
            return ConnectionSessionDistanceObservation(
                source: .vehicleSpecificOdometer,
                kilometers: sample.value,
                vehicleModelCode: sample.vehicleModelCode
            )
        }
        if let sample = verifiedSamples.last(where: {
            $0.request == OBDPIDRequest(service: 0x01, pid: 0xA6)
                || ($0.canonicalMetricKey == "odometer" && $0.request.service == 0x01)
        }) {
            return ConnectionSessionDistanceObservation(
                source: .odometer,
                kilometers: sample.value,
                vehicleModelCode: sample.vehicleModelCode
            )
        }
        if let sample = verifiedSamples.last(where: { $0.request == OBDPIDRequest(service: 0x01, pid: 0x31) }) {
            return ConnectionSessionDistanceObservation(
                source: .distanceSinceCodesCleared,
                kilometers: sample.value,
                vehicleModelCode: sample.vehicleModelCode
            )
        }
        return nil
    }

    /// 観測値を優先度付き定義順へ並べます。
    ///
    /// 責務: PID 観測一覧を高優先 PID が先頭になる安定表示順へ変換します。
    /// - Parameters:
    ///   - samples: 並べ替える PID 観測。
    ///   - supportedDefinitions: 初回周回で確定した取得対象定義一覧。
    ///   - pollingPolicy: 表示順を決める方針。
    /// - Returns: 高優先 PID を先頭にした観測一覧。
    static func ordered(
        _ samples: [OBDPIDSample],
        supportedDefinitions: [OBDPIDDefinition],
        pollingPolicy: OBDPIDPollingPolicy
    ) -> [OBDPIDSample] {
        let order = pollingPolicy.definitionsToPoll(from: supportedDefinitions, tick: 0).map(\.request)
        let ranks = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        return samples.sorted { ranks[$0.request, default: .max] < ranks[$1.request, default: .max] }
    }

    /// 表示状態から観測サンプル・件数・エラー表示を初期値へリセットします。
    ///
    /// 責務: 開始・車両更新再起動・サインアウトメモリ消去で共通する表示リセット処理を一元化します。
    /// - Parameters:
    ///   - state: 更新するテレメトリ表示状態。
    ///   - clearConnectionContext: 終端・車両・プローブ証跡も初期化する場合は `true`。
    static func resetDisplayMetrics(in state: inout LiveTelemetryState, clearConnectionContext: Bool) {
        state.failureKey = nil
        state.pauseStatus = nil
        state.samples = []
        state.supportedPIDCount = 0
        state.receivedResponseCount = 0
        state.lastAcquisitionLoadSummary = nil
        if clearConnectionContext {
            state.phase = .idle
            state.endpoint = nil
            state.vehicle = nil
            state.adapterProbeEvidence = nil
        }
    }

    /// 取得準備エラーに対応する表示段階・文言キー・セッション終了理由を返します。
    ///
    /// 責務: 取得準備で発生したエラーを共通の表示状態・エラーキー・Logging 終了理由へ変換します。
    static func preparationFailureOutcome(
        for error: Error
    ) -> (phase: LiveTelemetryState.Phase, failureKey: String, endReason: ConnectionSessionEndReason) {
        switch error {
        case OBDPIDTelemetryError.definitionCatalogUnavailable:
            (.failed, "telemetry.error.pid_catalog_unavailable", .acquisitionFailed)
        case OBDPIDTelemetryError.onlyExperimentalPIDsSelectable:
            (.failed, "telemetry.error.only_experimental_pids_selectable", .acquisitionFailed)
        case OBDPIDTelemetryError.unavailable:
            (.failed, "telemetry.error.unavailable", .acquisitionFailed)
        case OBDPIDTelemetryError.noVehicleResponse:
            (.idle, "telemetry.disconnected.no_response", .vehicleNoResponse)
        case OBDPIDTelemetryError.connectionLost:
            (.idle, "telemetry.disconnected.connection_lost", .connectionLost)
        default:
            (.failed, "telemetry.error.read_failed", .acquisitionFailed)
        }
    }
}
