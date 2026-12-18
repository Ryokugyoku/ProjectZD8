#if os(macOS)
import SwiftUI

/// macOS のセッション解析で iCloud Raw ログの取得率を示す進捗表示です。
struct MacOSSessionLogAnalysisDownloadProgress: View {
    /// 0〜1 の取得率です。
    let progress: Double
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// iCloud Raw ログの取得率をパーセントで表示します。
    ///
    /// 責務: 1 件の取得率を線形の進捗バーと等幅の百分率表示へ変換します。
    var body: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView(value: progress, total: 1)
                .progressViewStyle(.linear)
                .tint(DesignColorTokens.accentCyan)
            HStack {
                Label("analysis.download.progress", systemImage: "icloud.and.arrow.down")
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Text(progress, format: .percent.precision(.fractionLength(0)).locale(locale))
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .accessibilityIdentifier("macos-analysis-download-progress")
    }
}
#endif
