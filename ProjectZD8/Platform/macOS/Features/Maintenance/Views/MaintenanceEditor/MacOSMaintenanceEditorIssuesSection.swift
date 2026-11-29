#if os(macOS)
import SwiftUI

/// 保存できない理由と、直近の失敗を示す区画です。
struct MacOSMaintenanceEditorIssuesSection: View {
    /// 現在の入力の問題です。
    let issues: [MaintenanceDraftIssue]
    /// 直近の失敗を説明するキーです。
    let failureKey: String?

    /// 問題を1行ずつ並べます。
    ///
    /// 責務: 問題も失敗もなければ何も描画しません。
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(issues) { issue in
                Label(LocalizedStringKey(issue.localizationKey), systemImage: "exclamationmark.circle").foregroundStyle(.orange)
            }
            if let failureKey {
                Label(LocalizedStringKey(failureKey), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }
}
#endif
