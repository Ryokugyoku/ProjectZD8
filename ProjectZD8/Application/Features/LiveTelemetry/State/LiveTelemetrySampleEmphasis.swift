import ZD8Domain
/// ライブテレメトリ値の通常／注意強調判定です。
///
/// SwiftUI に依存しない決定論的ポリシーであり、標準車両向けの汎用安全閾値で `.normal` または `.caution` を判定します。
nonisolated enum LiveTelemetrySampleEmphasis: Equatable, Sendable {
    /// 通常範囲です。
    case normal
    /// ピーク値または注意が必要な範囲です。
    case caution

    /// PID サンプルの現在値から強調表示の要否を生成します。
    ///
    /// 責務: `evaluate(_:)` の結果で強調種別を初期化します。
    /// - Parameter sample: 判定対象の PID サンプル。
    init(sample: OBDPIDSample) {
        self = Self.evaluate(sample)
    }

    /// PID サンプルの現在値から強調表示の要否を判定します。
    ///
    /// 責務: 非有限値を除外した上で、対象 PID ごとの汎用安全閾値に基づき `.normal` または `.caution` を返します。
    /// - Parameter sample: 判定対象の PID サンプル。
    /// - Returns: 閾値を超えた場合は `.caution`、それ以外は `.normal`。
    static func evaluate(_ sample: OBDPIDSample) -> LiveTelemetrySampleEmphasis {
        guard sample.value.isFinite else { return .normal }
        return isCaution(request: sample.request, value: sample.value) ? .caution : .normal
    }

    /// 対象 PID と有限値に対する閾値判定を行います。
    ///
    /// 責務: 水温・エンジン油温・ZD8 AT 油温・制御モジュール電圧・エンジン回転数の汎用安全閾値を評価します。
    /// - Parameters:
    ///   - request: 判定対象の Service/PID。
    ///   - value: 有限の数値観測値。
    /// - Returns: 注意範囲に入っていれば `true`。
    private static func isCaution(request: OBDPIDRequest, value: Double) -> Bool {
        switch (request.service, request.pid) {
        case (0x01, 0x05):
            return value >= 105.0
        case (0x01, 0x5C), (0x21, 0x17):
            return value >= 120.0
        case (0x01, 0x42):
            return value < 11.8 || value > 15.0
        case (0x01, 0x0C):
            return value >= 6_500.0
        default:
            return false
        }
    }
}
