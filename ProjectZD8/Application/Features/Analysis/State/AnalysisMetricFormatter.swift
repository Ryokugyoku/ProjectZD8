import Foundation

/// 解析画面群（ハブ＋5 詳細画面）で共通使用する数値・単位・時間・容量フォーマット純粋ヘルパーです。
nonisolated enum AnalysisMetricFormatter {
    /// スコア（0...100）を整数または小数 1 桁文字列へ整形します。
    ///
    /// 責務: 有限値のみを表示用文字列へ変換し、`nil` や非有限値は `"--"` とします。
    /// - Parameters:
    ///   - score: 観察安定指標などのスコア値。
    ///   - fractionDigits: 小数点以下の表示桁数。
    /// - Returns: 整形済みスコア文字列。
    static func scoreText(_ score: Double?, fractionDigits: Int = 0) -> String {
        guard let score, score.isFinite else { return "--" }
        return fixedDecimal(score, fractionDigits: fractionDigits)
    }

    /// 比率（0.0...1.0）をパーセント表記（例: `"84%"` または `"84.2%"`）へ整形します。
    ///
    /// 責務: 0.0...1.0 にクランプした比率を百分率文字列へ変換します。
    /// - Parameters:
    ///   - ratio: `0.0...1.0` の比率。
    ///   - fractionDigits: 小数桁数（既定 0）。
    /// - Returns: 百分率文字列（`nil`・非有限時は `"--"`）。
    static func percentText(_ ratio: Double?, fractionDigits: Int = 0) -> String {
        guard let ratio, ratio.isFinite else { return "--" }
        let clamped = min(max(ratio, 0.0), 1.0) * 100.0
        return "\(fixedDecimal(clamped, fractionDigits: fractionDigits)) %"
    }

    /// 符号付きパーセント差分（例: `"+3.2 %"` / `"-1.4 %"`）を整形します。
    ///
    /// 責務: 燃料トリム等の正負方向が分かる符号付き百分率文字列を生成します。
    /// - Parameters:
    ///   - value: パーセント値。
    ///   - fractionDigits: 小数桁数（既定 1）。
    /// - Returns: 符号付き文字列。`nil` 時は `nil`。
    static func signedPercentText(_ value: Double?, fractionDigits: Int = 1) -> String? {
        guard let value, value.isFinite else { return nil }
        return signedText(value, suffix: " %", fractionDigits: fractionDigits)
    }

    /// 数値へ単位を付けた文字列を生成します（`nil`・非有限時は `nil`）。
    ///
    /// 責務: 温度・電圧・回転数・車速・距離などの計測値を一貫した小数桁と単位で整形します。
    /// - Parameters:
    ///   - value: 計測値。
    ///   - unit: 単位文字列。
    ///   - fractionDigits: 小数桁数。
    /// - Returns: `"115.0 °C"` 形式の文字列。`nil` 時は `nil`。
    static func optionalUnitText(_ value: Double?, unit: String, fractionDigits: Int = 1) -> String? {
        guard let value, value.isFinite else { return nil }
        return "\(fixedDecimal(value, fractionDigits: fractionDigits)) \(unit)"
    }

    /// 数値へ単位を付けた文字列を生成します（`nil`・非有限時は `"--"`）。
    ///
    /// 責務: 欠損値でもプレースホルダーが必要な表示枠向けの単位付き文字列を生成します。
    static func unitTextOrDash(_ value: Double?, unit: String, fractionDigits: Int = 1) -> String {
        optionalUnitText(value, unit: unit, fractionDigits: fractionDigits) ?? "--"
    }

    /// 符号付き数値へ単位を付けた文字列を生成します（例: `"-1.2 km/L"`、`"+45 rpm"`）。
    ///
    /// 責務: ウォーターフォール差分や回転数ドリフト差分の方向を明示します。
    static func signedUnitText(_ value: Double?, unit: String, fractionDigits: Int = 1) -> String? {
        guard let value, value.isFinite else { return nil }
        return signedText(value, suffix: " \(unit)", fractionDigits: fractionDigits)
    }

    /// 秒数を読みやすい継続時間表記（例: `"45 s"`, `"12 m 30 s"`, `"1 h 15 m"`）へ整形します。
    ///
    /// 責務: 熱負荷滞在時間や運転スタイル累積時間を直感的な時間表記へ変換します。
    static func durationText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0 s" }
        let total = max(0, Int(seconds.rounded()))
        if total < 60 {
            return "\(total) s"
        }
        let minutes = total / 60
        let remainingSeconds = total % 60
        if minutes < 60 {
            return remainingSeconds == 0 ? "\(minutes) m" : "\(minutes) m \(remainingSeconds) s"
        }
        let hours = minutes / 60
        let remainingMinutes = minutes % 60
        return remainingMinutes == 0 ? "\(hours) h" : "\(hours) h \(remainingMinutes) m"
    }

    /// バイト数をロケール非依存または標準単位の容量表記へ整形します。
    ///
    /// 責務: 一括ダウンロード確認アラート・バナー用の推定データ容量文字列を生成します。
    static func byteCountText(_ bytes: Int64) -> String {
        let clamped = max(0, bytes)
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        formatter.includesUnit = true
        return formatter.string(fromByteCount: clamped)
    }

    /// 小数桁数を固定した POSIX ロケール準拠の数値文字列を返します。
    ///
    /// 責務: 単位・符号付きテキストの桁揃えと負ゼロ回避を一貫化します。
    static func fixedDecimal(_ value: Double, fractionDigits: Int) -> String {
        let normalized = normalizedValue(value, fractionDigits: fractionDigits)
        return formatNormalized(normalized, fractionDigits: fractionDigits)
    }

    /// 丸め境界により `0.0` 表示となる微小値に対する符号なし統一フォーマットを返します。
    ///
    /// 責務: `+0.0 %` のような正符号付きゼロ表示を防止し、表示上の 0.0 は符号なしに揃えます。
    private static func signedText(_ value: Double, suffix: String, fractionDigits: Int) -> String {
        let normalized = normalizedValue(value, fractionDigits: fractionDigits)
        let formatted = formatNormalized(normalized, fractionDigits: fractionDigits)
        let zeroString = formatNormalized(0.0, fractionDigits: fractionDigits)
        let sign = (normalized > 0 && formatted != zeroString) ? "+" : ""
        return "\(sign)\(formatted)\(suffix)"
    }

    /// 指定桁数の半値未満を `0.0` へ正規化し、負ゼロや微小ゼロの丸め揺らぎを吸収します。
    ///
    /// 責務: 表示桁数に応じたゼロしきい値判定を一元化します。
    private static func normalizedValue(_ value: Double, fractionDigits: Int) -> Double {
        let digits = max(0, fractionDigits)
        let threshold = pow(10.0, -Double(digits)) * 0.5
        return abs(value) < threshold ? 0.0 : value
    }

    /// 正規化済みの値を POSIX ロケール固定で小数文字列へ変換します。
    ///
    /// 責務: 全単位・百分率フォーマットの桁数と小数点記号を統一します。
    private static func formatNormalized(_ normalized: Double, fractionDigits: Int) -> String {
        let digits = max(0, fractionDigits)
        return String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), normalized)
    }
}
