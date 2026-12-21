#if os(macOS)
import Foundation
import ZD8Domain

/// macOS Garage 左ペインの車両行サブタイトル文字列を組み立てる純粋プレゼンテーションロジックです。
enum MacOSGarageSidebarPresentation {
    /// 左ペイン車両行の 2 行目に表示する補足文字列を現在ロケールで返します。
    ///
    /// 責務: スペック副題（未設定時は識別子）を基底とし、記録済みセッションが 1 件以上ある場合のみ単位付き件数を結合します。
    /// - Parameters:
    ///   - vehicle: 対象の車両プロフィール。
    ///   - activity: 対象車両の接続・ログ集計。
    ///   - locale: 単位表現の解決に使うロケール。既定は現在の自動更新ロケールです。
    ///   - bundle: ローカライズ文字列を取得する基準バンドル。既定は `.main` です。
    /// - Returns: 2 行目に表示する整形済み補足文字列。
    static func rowSubtitle(
        for vehicle: VehicleProfile,
        activity: VehicleActivitySummary,
        locale: Locale = .autoupdatingCurrent,
        bundle: Bundle = .main
    ) -> String {
        let subtitle = GaragePresentationContent.subtitleText(for: vehicle)
        let base = subtitle ?? GaragePresentationContent.displayIdentifierText(for: vehicle)
        guard activity.sessionCount > 0 else {
            return base
        }
        let targetBundle = GaragePresentationContent.resolvedBundle(for: locale, baseBundle: bundle)
        let format = targetBundle.localizedString(
            forKey: "garage.sidebar.session_count %lld",
            value: nil,
            table: nil
        )
        let sessionText = String(format: format, locale: locale, Int64(activity.sessionCount))
        return "\(base) • \(sessionText)"
    }
}
#endif
