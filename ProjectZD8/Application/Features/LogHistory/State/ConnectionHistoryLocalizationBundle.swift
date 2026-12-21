import Foundation

/// 接続履歴機能の表示文字列をアプリ内設定ロケールに応じて解決するバンドル補助です。
///
/// `Analysis` など他機能の実装へ依存せず、`LogHistory` 内で閉じて `.lproj` バンドル解決と文言取得を行います。
enum ConnectionHistoryLocalizationBundle {
    /// 指定された Locale に対応するローカライズ済みバンドルを解決します。
    ///
    /// 責務: カスタムバンドルまたはシステム設定追従時は基準バンドルを返し、`.main` かつ明示 Locale 指定時は一致する `.lproj` バンドルを返します。
    /// - Parameters:
    ///   - locale: 解決対象の Locale。
    ///   - baseBundle: 基準とするバンドル。既定は `.main`。
    /// - Returns: 文言解決に使用する `Bundle`。
    nonisolated static func resolvedBundle(for locale: Locale, baseBundle: Bundle = .main) -> Bundle {
        guard baseBundle == .main else {
            return baseBundle
        }
        if locale == .autoupdatingCurrent || locale == .current {
            return baseBundle
        }
        var preferences = [locale.identifier]
        if let languageCode = locale.language.languageCode?.identifier,
           !preferences.contains(languageCode) {
            preferences.append(languageCode)
        }
        guard let match = Bundle.preferredLocalizations(
            from: baseBundle.localizations,
            forPreferences: preferences
        ).first,
              let path = baseBundle.path(forResource: match, ofType: "lproj"),
              let lprojBundle = Bundle(path: path) else {
            return baseBundle
        }
        return lprojBundle
    }

    /// 指定されたキーのローカライズ済み文字列を Locale に応じたバンドルから取得します。
    ///
    /// 責務: 解決した `.lproj` バンドルから文言を引き当て、未検出時はバンドル標準のフォールバックを返します。
    /// - Parameters:
    ///   - key: String Catalog のローカライズキー。
    ///   - locale: 表示対象の Locale。
    ///   - baseBundle: 基準とするバンドル。既定は `.main`。
    /// - Returns: 指定 Locale 向けの表示文字列。
    nonisolated static func localizedString(
        _ key: String,
        locale: Locale,
        baseBundle: Bundle = .main
    ) -> String {
        resolvedBundle(for: locale, baseBundle: baseBundle)
            .localizedString(forKey: key, value: nil, table: nil)
    }
}
