import Foundation
import ZD8Domain

/// `Analysis` Feature へ返す走行環境データの読込・取得結果です。
///
/// 未取得や失敗を晴れ・無風などのダミー値へ潰さず、`.unavailable(reason)` で明示的に表現します。
nonisolated enum SessionEnvironmentWeatherResult: Equatable, Sendable {
    /// 取得または復元済みの走行環境スナップショットが利用可能。
    case available(DrivingEnvironmentSnapshot)
    /// 環境データが利用できない（理由付き）。
    case unavailable(SessionEnvironmentUnavailableReason)
}
