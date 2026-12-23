#if os(macOS)
import SwiftUI

/// macOS の車両一覧・詳細画面で法定検査期限を 3 段階配色＋通常表示の等幅数字バッジとして描画します。
struct MacOSVehicleInspectionBadge: View {
    /// 表示対象の法定検査期限プレゼンテーションです。
    let presentation: GaragePresentationContent.InspectionDeadlinePresentation
    /// 満了年月日をバッジ内に併記するかどうかです。
    var showsDate: Bool = true

    /// 検査種別ラベル・任意満了日・残日数ステータスをカプセル型バッジとして描画します。
    ///
    /// 責務: 超過（赤）・30日以内（オレンジ）・60日以内（シアン）・61日以上（控えめ通常表示）を区別して提示します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: symbolName)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.labelKey))
            if showsDate {
                Text(verbatim: "•")
                    .opacity(0.6)
                Text(verbatim: presentation.formattedDate)
            }
            Text(verbatim: "•")
                .opacity(0.6)
            Text(verbatim: presentation.statusText)
        }
        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
        .foregroundStyle(foregroundColor)
        .lineLimit(1)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(backgroundColor, in: Capsule(style: DesignRadiusTokens.cornerStyle))
        .overlay {
            Capsule(style: DesignRadiusTokens.cornerStyle)
                .strokeBorder(borderColor, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("macos-vehicle-inspection-badge")
    }

    /// 期限ステータスに対応する前景色です。
    private var foregroundColor: Color {
        switch presentation.status {
        case .overdue:
            DesignColorTokens.destructiveRed
        case .dueSoon:
            DesignColorTokens.warningPeakOrange
        case .upcoming:
            DesignColorTokens.accentCyan
        case .scheduled:
            DesignColorTokens.textSecondary
        }
    }

    /// 期限ステータスに対応する背景色です。
    private var backgroundColor: Color {
        switch presentation.status {
        case .overdue:
            DesignColorTokens.destructiveRed.opacity(0.14)
        case .dueSoon:
            DesignColorTokens.warningPeakOrange.opacity(0.14)
        case .upcoming:
            DesignColorTokens.accentCyan.opacity(0.14)
        case .scheduled:
            DesignColorTokens.backgroundSecondary
        }
    }

    /// 期限ステータスに対応する境界線色です。
    private var borderColor: Color {
        switch presentation.status {
        case .overdue, .dueSoon, .upcoming:
            foregroundColor.opacity(0.35)
        case .scheduled:
            DesignColorTokens.separatorSubtle
        }
    }

    /// 期限ステータスに対応する SF Symbol 名です。
    private var symbolName: String {
        switch presentation.status {
        case .overdue:
            "exclamationmark.octagon.fill"
        case .dueSoon:
            "exclamationmark.triangle.fill"
        case .upcoming:
            "calendar.badge.clock"
        case .scheduled:
            "calendar"
        }
    }
}
#endif
