#if os(macOS)
import SwiftUI

/// 保存できない理由を示す区画です。
struct MacOSMaintenanceEditorIssuesSection: View {
    /// 現在の入力の問題です。
    let issues: [MaintenanceDraftIssue]

    /// 問題を 1 行ずつ並べます。
    ///
    /// 責務: 問題がなければ何も描画しません。
    @ViewBuilder
    var body: some View {
        if !issues.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ForEach(issues) { issue in
                    Label(LocalizedStringKey(issue.localizationKey), systemImage: "exclamationmark.circle")
                        .font(DesignTypographyTokens.footnote)
                        .foregroundStyle(DesignColorTokens.warningPeakOrange)
                }
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        }
    }
}
#endif
