#if os(iOS)
import SafariServices
import SwiftUI

/// `SFSafariViewController` を表示するシート用ラッパーです（URL やページ本文の自動取得は行いません）。
struct IOSSafariSpecificationBrowserSheet: UIViewControllerRepresentable {
    /// Safari で開く検証済みの安全な HTTPS URL です。
    let url: URL

    /// 閲覧専用の `SFSafariViewController` を生成します。
    ///
    /// 責務: ユーザーが手動でページを閲覧し URL や仕様テキストをコピーできるよう、非自動取得の Safari シートを構築します。
    /// - Parameter context: UIKit 連携コンテキスト。
    /// - Returns: 構成済みの `SFSafariViewController`。
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.dismissButtonStyle = .close
        controller.preferredControlTintColor = UIColor(DesignColorTokens.accentCyan)
        return controller
    }

    /// 表示中コントローラの状態更新を処理します（URL 差し替えはシート再表示で行うため無操作）。
    ///
    /// 責務: `UIViewControllerRepresentable` 要件を満たしつつ、閲覧中 URL の自動読み取りや外部介入を行わないことを保ちます。
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}
#endif
