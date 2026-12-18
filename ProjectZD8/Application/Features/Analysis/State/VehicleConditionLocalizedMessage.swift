import Foundation

/// ローカライズキーと型付き書式引数を保持し、View 側で Locale 追従解決するための純粋メッセージ記述子です。
nonisolated struct VehicleConditionLocalizedMessage: Equatable, Sendable {
    /// 書式文字列へ埋め込む型付き引数です。
    nonisolated enum Argument: Equatable, Sendable {
        /// 整数引数です（`%lld` 向け）。
        case int(Int)
        /// 浮動小数点引数と表示小数桁数です（`%@` または整形済み文字列向け）。
        case double(Double, fractionDigits: Int)
        /// 入れ子でローカライズ解決するキー引数です。
        case localizedKey(String)
    }

    /// `Localizable.xcstrings` の書式キーです。
    let key: String
    /// 書式キーへ適用する引数一覧です。
    let arguments: [Argument]

    /// キーと引数を固定してメッセージ記述子を生成します。
    ///
    /// 責務: UI 非依存のままローカライズキーと構造化引数を保持します。
    init(key: String, arguments: [Argument] = []) {
        self.key = key
        self.arguments = arguments
    }

    /// 指定した Locale と Bundle を用いて表示文字列へ解決します。
    ///
    /// 責務: 型付き引数をロケール準拠の文字列表現へ変換し、書式文字列へ適用します。
    /// - Parameters:
    ///   - locale: 数値整形と文字列書式に適用する Locale。
    ///   - bundle: キーを解決する言語バンドル。
    /// - Returns: 解決済みの表示文字列。
    func resolve(locale: Locale = .autoupdatingCurrent, bundle: Bundle = .main) -> String {
        let targetBundle = SessionLogAnalysisTextFormatter.resolvedBundle(for: locale, baseBundle: bundle)
        let format = targetBundle.localizedString(forKey: key, value: nil, table: nil)
        guard !arguments.isEmpty else {
            return format
        }
        let cVarArgs: [any CVarArg] = arguments.map { argument in
            switch argument {
            case let .int(value):
                return value
            case let .double(value, fractionDigits):
                return value.formatted(
                    .number
                        .precision(.fractionLength(0...max(0, fractionDigits)))
                        .locale(locale)
                )
            case let .localizedKey(nestedKey):
                return targetBundle.localizedString(forKey: nestedKey, value: nil, table: nil)
            }
        }
        return String(format: format, locale: locale, arguments: cVarArgs)
    }
}
