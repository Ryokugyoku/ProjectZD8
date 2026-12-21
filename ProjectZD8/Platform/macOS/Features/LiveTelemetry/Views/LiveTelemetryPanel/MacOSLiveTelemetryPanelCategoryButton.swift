#if os(macOS)
import SwiftUI
import ZD8Domain

/// PID 分類を代表値付きで示し、押すとその分類の一覧へ切り替えるフィルタチップです。
struct MacOSLiveTelemetryPanelCategoryButton: View {
    /// チップの最小高さ（pt）です。
    private static let chipMinHeight: CGFloat = 34

    /// 表示する PID 分類です。
    let category: OBDPIDCategory
    /// 分類の代表値です。分類にサンプルがなければ `nil` です。
    let representative: OBDPIDSample?
    /// この分類を選択中かどうかです。
    let isSelected: Bool
    /// この分類の選択を通知するクロージャです。
    let onSelect: () -> Void

    /// 数値の整形に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 記号、分類名、代表値を横に並べたカプセル形のフィルタチップを描画します。
    ///
    /// 責務: 選択中は薄シアン背景とシアン枠線、非選択時はカードサーフェスで分類チップを描画します。
    var body: some View {
        Button(action: onSelect) {
            chipContent
                .padding(.horizontal, DesignSpacingTokens.md)
                .padding(.vertical, DesignSpacingTokens.xs)
                .frame(minHeight: Self.chipMinHeight)
                .modifier(CategoryChipSurfaceModifier(isSelected: isSelected))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// アイコン、分類名、代表値を横に並べたチップ内部レイアウトです。
    private var chipContent: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: LiveTelemetrySampleSymbols.categorySymbol(for: category))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text(LocalizedStringKey(category.nameKey))
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            if let representative {
                Text(verbatim: LiveTelemetrySampleFormatter().detailValueWithUnitText(representative, locale: locale))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.bold))
                    .foregroundStyle(isSelected ? DesignColorTokens.textPrimary : DesignColorTokens.textSecondary)
            }
        }
        .lineLimit(1)
    }
}

/// 選択状態に応じて薄シアン強調または `.contentCard` サーフェスを切り替える内部モディファイアです。
private struct CategoryChipSurfaceModifier: ViewModifier {
    /// 選択状態かどうかです。
    let isSelected: Bool

    /// 選択中は薄シアン背景とシアン枠線のカプセル、非選択時はカードサーフェスを適用します。
    ///
    /// 責務: Light / Dark 双方で十分なコントラストを保ちながらフィルタチップの選択状態を区別します。
    /// - Parameter content: 装飾対象の View。
    /// - Returns: サーフェスを適用した View。
    @ViewBuilder
    func body(content: Content) -> some View {
        if isSelected {
            let capsule = Capsule(style: DesignRadiusTokens.cornerStyle)
            content
                .background(DesignColorTokens.accentCyan.opacity(0.16), in: capsule)
                .overlay {
                    capsule.strokeBorder(DesignColorTokens.accentCyan, lineWidth: 1.5)
                }
        } else {
            content.designSurface(.contentCard(cornerRadius: DesignRadiusTokens.capsule))
        }
    }
}
#endif
