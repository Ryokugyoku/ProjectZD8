#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車両不明ログの紐付け画面で、紐付け先の候補の車両1台と選択状態を描画する行です。
struct IOSVehicleUnknownSessionAssignmentVehicleRow: View {
    /// 描画する車両です。
    let vehicle: VehicleProfile
    /// 選ばれているかどうかです。
    let isSelected: Bool
    /// 選んだことを通知するクロージャです。
    let select: () -> Void

    /// 車両の名前と識別子、選択の印を提供します。
    ///
    /// 責務: 1台の車両を描画し、タップで選んだことを通知します。
    var body: some View {
        Button(action: select) {
            HStack(spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: IOSVehicleUnknownSessionMetrics.rowSpacing) {
                    Text(vehicle.name)
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(vehicle.displayIdentifier)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer(minLength: 0)
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
#endif
