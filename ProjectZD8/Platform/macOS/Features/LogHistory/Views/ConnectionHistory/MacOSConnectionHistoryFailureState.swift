#if os(macOS)
import SwiftUI

/// 履歴保存先を利用できない状態と再試行操作を示す失敗状態です。
struct MacOSConnectionHistoryFailureState: View {
    /// 再試行ボタンの押下時に呼ぶ操作です。
    let retry: () -> Void

    /// 警告アイコン、説明、再試行ボタンを描画します。
    ///
    /// 責務: 保存先の利用不能をオレンジ色の警告カードと再試行操作へ配置します。
    var body: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        VStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "externaldrive.badge.exclamationmark")
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            Text("history.error.storage")
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.center)
            Button("history.error.retry", action: retry)
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity)
        .background(DesignColorTokens.warningPeakOrange.opacity(0.08), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.warningPeakOrange.opacity(0.28), lineWidth: 1)
        }
    }
}
#endif
