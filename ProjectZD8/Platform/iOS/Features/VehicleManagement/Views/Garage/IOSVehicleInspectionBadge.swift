#if os(iOS)
import SwiftUI

/// iPhone の車両カードで法定検査期限を 3 段階配色＋通常表示の等幅数字バッジとして描画します。
struct IOSVehicleInspectionBadge: View {
    /// 表示対象の法定検査期限プレゼンテーションです。
    let presentation: GaragePresentationContent.InspectionDeadlinePresentation

    /// 検査種別ラベル・満了日・残日数ステータスを視認性の高いバッジとして描画します。
    ///
    /// 責務: 超過（赤）・30日以内（オレンジ）・60日以内（シアン）・61日以上（控えめ通常表示）を区別して提示します。
    var body: some View {
        ViewThatFits(in: .horizontal) {
            singleLineContent
            wrappedContent
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(backgroundColor, in: shape)
        .overlay {
            shape.strokeBorder(borderColor, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ios-vehicle-inspection-badge")
    }

    /// 1 行に収まる場合の横並びレイアウトです。
    private var singleLineContent: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: symbolName)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(presentation.labelKey))
            Text(verbatim: "•")
                .opacity(0.6)
            Text(verbatim: presentation.formattedDate)
            Text(verbatim: "•")
                .opacity(0.6)
            Text(verbatim: presentation.statusText)
        }
        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
        .lineLimit(1)
    }

    /// 文字サイズ拡大などで 1 行に収まらない場合の 2 行レイアウトです。
    private var wrappedContent: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: symbolName)
                    .accessibilityHidden(true)
                Text(LocalizedStringKey(presentation.labelKey))
                Text(verbatim: "•")
                    .opacity(0.6)
                Text(verbatim: presentation.statusText)
            }
            Text(verbatim: presentation.formattedDate)
                .opacity(0.85)
        }
        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
    }

    /// バッジ外枠の角丸形状です。
    private var shape: RoundedRectangle {
        DesignRadiusTokens.shape(DesignRadiusTokens.sm)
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
