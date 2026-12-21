#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車両不明ログの紐付け画面で、1件のログと選択状態を描画する行です。
struct IOSVehicleUnknownSessionAssignmentSessionRow: View {
    /// 描画するログです。
    let session: ConnectionSession
    /// 選ばれているかどうかです。
    let isSelected: Bool
    /// 選択を切り替えたことを通知するクロージャです。
    let toggle: () -> Void

    /// ログの開始日時と識別子、選択の印を提供します。
    ///
    /// 責務: 1件のログを等幅数字で描画し、タップで選択の切り替えを通知します。
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: "questionmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                VStack(alignment: .leading, spacing: IOSVehicleUnknownSessionMetrics.rowSpacing) {
                    Text(session.startedAt, format: .dateTime.year().month().day().hour().minute())
                        .designNumericFont(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(ConnectionHistorySessionTextFormatter().shortID(session.id))
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
#endif
