import ZD8Domain
/// ホームに差し込むリアルタイム表示パネルの表示内容です。
///
/// iOSとmacOSで共通の判定です。接続中でない時は古い値を出さず、失敗の理由と再試行だけを出します。
struct LiveTelemetryPanelContent: Equatable {
    /// 実験的PIDを表示に含める設定かどうかです。
    let showsExperimentalPIDs: Bool
    /// 状態バナーです。表示する状態がなければ `nil` です。
    let banner: LiveTelemetryStatusBanner?
    /// 現在値を表示するかどうかです。接続中で、表示可能なサンプルが1件以上ある時だけ `true` です。
    let showsSamples: Bool
    /// 再試行操作を表示するかどうかです。失敗中で、再試行に必要な接続先と車両がそろう時だけ `true` です。
    let showsRetry: Bool
    /// 応答したPIDの件数です。接続中で1件以上ある時だけ値を持ちます。
    let respondingPIDCount: Int?
    /// サンプルの振り分け結果です。
    let groups: LiveTelemetrySampleGroups
    /// 注意範囲（`.caution`）に該当するサンプルの件数です。値を非表示の時は 0 です。
    let cautionCount: Int
    /// パネルに描くものが何もないかどうかです。
    let isEmpty: Bool

    /// リアルタイム表示の状態からパネルの表示内容を生成します。
    ///
    /// 責務: 取得状態をバナー・現在値・再試行・応答件数・注意件数の表示可否へ変換し、`showsExperimentalPIDs` に応じた表示境界を適用します。
    /// - Parameters:
    ///   - state: 現在のリアルタイム表示状態。
    ///   - showsExperimentalPIDs: `.experimental` サンプルを表示に含めるかどうか（既定は `false`）。
    init(state: LiveTelemetryState, showsExperimentalPIDs: Bool = false) {
        self.showsExperimentalPIDs = showsExperimentalPIDs
        banner = LiveTelemetryStatusBanner(state: state)
        let sampleGroups = LiveTelemetrySampleGroups(
            samples: state.samples,
            showsExperimentalPIDs: showsExperimentalPIDs
        )
        let shouldShowSamples = state.isConnectionActive && !sampleGroups.samples.isEmpty
        showsSamples = shouldShowSamples
        showsRetry = state.phase == .failed && state.endpoint != nil && state.vehicle != nil
        respondingPIDCount = state.isConnectionActive && state.supportedPIDCount > 0 ? state.supportedPIDCount : nil
        groups = sampleGroups
        cautionCount = shouldShowSamples
            ? sampleGroups.samples.count { Self.emphasis(for: $0) == .caution }
            : 0
        isEmpty = banner == nil && !showsSamples && !showsRetry
    }

    /// 1件のサンプルに対する強調種別を返します。
    ///
    /// 責務: View が閾値判定ロジックを持たずに `.normal` / `.caution` を参照できるよう `LiveTelemetrySampleEmphasis` へ委譲します。
    /// - Parameter sample: 判定対象の PID サンプル。
    /// - Returns: サンプル値の強調種別。
    func emphasis(for sample: OBDPIDSample) -> LiveTelemetrySampleEmphasis {
        Self.emphasis(for: sample)
    }

    /// 1件のサンプルに対する強調種別を返します。
    ///
    /// 責務: `LiveTelemetrySampleEmphasis.evaluate(_:)` を呼び出して通常／注意を判定します。
    /// - Parameter sample: 判定対象の PID サンプル。
    /// - Returns: サンプル値の強調種別。
    static func emphasis(for sample: OBDPIDSample) -> LiveTelemetrySampleEmphasis {
        LiveTelemetrySampleEmphasis.evaluate(sample)
    }
}
