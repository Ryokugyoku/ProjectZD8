#if os(iOS)
import SwiftUI

/// 入力の問題と、直近の失敗を示すセクションです。
struct IOSMaintenanceEditorIssuesSection: View {
    /// 示す入力の問題です。
    let issues: [MaintenanceDraftIssue]
    /// 直近の失敗を説明するローカライズキーです。
    let failureKey: String?

    /// 問題と失敗があれば、1件ずつ警告として並べます。
    ///
    /// 責務: 保存できない理由を、その場で見える形にします。
    @ViewBuilder
    var body: some View {
        if !issues.isEmpty || failureKey != nil {
            Section {
                ForEach(issues) { issue in
                    Label(LocalizedStringKey(issue.localizationKey), systemImage: "exclamationmark.circle")
                        .foregroundStyle(.orange)
                }
                if let failureKey {
                    Label(LocalizedStringKey(failureKey), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
        }
    }
}
#endif
