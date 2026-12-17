#if os(iOS)
import SwiftUI

/// 履歴の保存先を利用できない状態と再試行操作を示す表示です。
struct IOSConnectionHistoryFailureState: View {
    /// 再試行が選ばれたことを通知します。
    let retry: () -> Void

    /// 失敗のアイコン、説明、再試行ボタンを描画します。
    ///
    /// 責務: 保存先を利用できないことを再試行操作付きの表示へ配置します。
    var body: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            Text("history.error.storage")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.center)
            Button("history.error.retry", action: retry)
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
        }
        .padding(.vertical, DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity)
    }
}
#endif
