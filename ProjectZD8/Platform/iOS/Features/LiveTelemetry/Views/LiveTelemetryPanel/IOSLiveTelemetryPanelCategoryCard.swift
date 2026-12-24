#if os(iOS)
import SwiftUI
import ZD8Domain

/// テレメトリ詳細グループ内で 1 分類の収録数と代表値を示す遷移行です。
struct IOSLiveTelemetryPanelCategoryCard: View {
    /// 表示する PID 分類です。
    let category: OBDPIDCategory
    /// 分類に含まれる応答済み PID の数です。
    let count: Int
    /// 分類の代表値です。分類が空なら `nil` です。
    let representative: OBDPIDSample?
    /// 実験的（`.experimental`）PID の暫定生値と HEX バイト列を表示するかどうかです。
    let showsExperimentalPIDs: Bool

    /// 数値の整形と言語書式に使う現在のロケールです。
    @Environment(\.locale) private var locale

    /// 分類行を生成します。
    ///
    /// 責務: 対象分類・件数・代表値・実験 PID 表示設定を保持します。
    init(
        category: OBDPIDCategory,
        count: Int,
        representative: OBDPIDSample?,
        showsExperimentalPIDs: Bool = false
    ) {
        self.category = category
        self.count = count
        self.representative = representative
        self.showsExperimentalPIDs = showsExperimentalPIDs
    }

    /// 分類のアイコン、名称、項目数、代表値、遷移インジケーターを横に並べます。
    ///
    /// 責務: 1件の PID 分類をグループ化リスト内の Apple HIG 準拠行として描画します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            categoryIcon
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(category.nameKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("telemetry.category.count \(count)")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.sm)
            if let representative {
                representativeValue(representative)
            }
            Image(systemName: "chevron.right")
                .font(DesignTypographyTokens.caption.weight(.bold))
                .foregroundStyle(DesignColorTokens.textTertiary)
        }
        .padding(.horizontal, IOSLiveTelemetryPanelMetrics.categoryRowHorizontalPadding)
        .padding(.vertical, IOSLiveTelemetryPanelMetrics.categoryRowVerticalPadding)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// 分類を表す記号を角丸の枠に入れた表示です。
    private var categoryIcon: some View {
        let shape = DesignRadiusTokens.shape(IOSLiveTelemetryPanelMetrics.categoryIconCornerRadius)
        return Image(systemName: LiveTelemetrySampleSymbols.categorySymbol(for: category))
            .font(.body.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .frame(width: IOSLiveTelemetryPanelMetrics.categoryIconSize, height: IOSLiveTelemetryPanelMetrics.categoryIconSize)
            .background(DesignColorTokens.accentCyan.opacity(0.12), in: shape)
    }

    /// 代表値の数値と単位を右寄せで示します。
    ///
    /// 責務: 1件の代表サンプルを等幅数字の数値と単位の縦並び表示へ変換し、実験的 PID 時は控えめなバッジと HEX 列を添えます。
    /// - Parameter sample: 分類の代表サンプル。
    /// - Returns: 数値と単位の縦並び。
    private func representativeValue(_ sample: OBDPIDSample) -> some View {
        let isCaution = LiveTelemetrySampleEmphasis.evaluate(sample) == .caution
        let presentation = LiveTelemetrySampleExperimentalPresentation(
            sample: sample,
            showsExperimentalPIDs: showsExperimentalPIDs,
            locale: locale
        )
        return VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: DesignSpacingTokens.xs) {
                if presentation.showsExperimentalBadge {
                    DesignStatusCapsuleBadge(
                        titleKey: presentation.badgeTitleKey,
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.14),
                        horizontalPadding: DesignSpacingTokens.sm
                    )
                }
                Text(verbatim: presentation.primaryValueText)
                    .designNumericFont(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textPrimary)
            }
            if !presentation.unitText.isEmpty {
                Text(verbatim: presentation.unitText)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(isCaution ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary)
            }
            if let hexText = presentation.rawPayloadHexText {
                Text(verbatim: hexText)
                    .designNumericFont(DesignTypographyTokens.caption.monospaced())
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}
#endif
