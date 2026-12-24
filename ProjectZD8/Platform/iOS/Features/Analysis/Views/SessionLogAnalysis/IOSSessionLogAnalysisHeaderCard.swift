#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone のセッション解析画面で、対象車両・開始日時・サンプル品質をコンパクトに示すヘッダーカードです。
struct IOSSessionLogAnalysisHeaderCard: View {
    /// 表示対象のセッションです。
    let session: ConnectionSession
    /// 読込済みの時系列サンプル件数です。
    let sampleCount: Int
    /// 数式変換できた件数です。
    let decodedCount: Int
    /// Raw のまま保持している件数です。
    let rawOnlyCount: Int
    /// 単一セッションに適用された定義リビジョン・採用 PID インスペクター情報です。
    var appliedInspector: AnalysisCalculationInspectorPresentation? = nil
    /// 算出根拠 `ⓘ` インスペクターを開く操作です。
    var onOpenInspector: () -> Void = {}
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 車両情報・開始日時・車種バッジと 3 種のサンプル件数行を描画します。
    ///
    /// 責務: 1 件のセッション識別情報とサンプル品質概要を `DesignSurfaceStyle.contentCard` にまとめて表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            topRow
            Divider()
            sampleQualityRow
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 車両名・開始日時・車種バッジの上段行です。
    private var topRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            Image(systemName: "chart.xyaxis.line")
                .font(.title3.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(width: 40, height: 40)
                .background(
                    DesignColorTokens.accentCyan.opacity(0.12),
                    in: DesignRadiusTokens.shape(DesignRadiusTokens.button)
                )
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                vehicleTitle
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                Text(session.startedAt, format: dateFormatStyle)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            if let modelCode = session.distanceSourceModelCode {
                VehicleModelBadge(modelCode: modelCode)
            }
            if appliedInspector != nil {
                Button(action: onOpenInspector) {
                    Image(systemName: "info.circle")
                        .font(DesignTypographyTokens.subheadline)
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .frame(
                            minWidth: IOSAnalysisMetrics.inspectorButtonSize,
                            minHeight: IOSAnalysisMetrics.inspectorButtonSize
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.title")))
                .accessibilityIdentifier("ios-session-analysis-definition-inspector")
            }
        }
    }

    /// 車両名または紐付け保留中の表示です。
    @ViewBuilder
    private var vehicleTitle: some View {
        if let vehicleName = session.vehicle?.name {
            Text(verbatim: vehicleName)
        } else {
            Text("history.vehicle.pending")
        }
    }

    /// 読込・変換済み・Raw のみのサンプル品質コンパクト行です。
    private var sampleQualityRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            sampleStat(
                value: sampleCount,
                key: "analysis.summary.samples",
                color: DesignColorTokens.accentCyan
            )
            Spacer(minLength: 0)
            sampleStat(
                value: decodedCount,
                key: "analysis.summary.decoded",
                color: DesignColorTokens.connectedGreen
            )
            Spacer(minLength: 0)
            sampleStat(
                value: rawOnlyCount,
                key: "analysis.summary.raw",
                color: DesignColorTokens.warningPeakOrange
            )
        }
    }

    /// 1 項目のサンプル件数とラベルを縦に並べます。
    ///
    /// 責務: 件数を等幅数字、見出しを補助テキストとして表示します。
    /// - Parameters:
    ///   - value: 表示する件数。
    ///   - key: 項目のローカライズキー。
    ///   - color: 件数のアクセント色。
    /// - Returns: サンプル件数表示。
    private func sampleStat(value: Int, key: LocalizedStringKey, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value.formatted(.number.locale(locale)))
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.bold))
                .foregroundStyle(color)
            Text(key)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    /// 開始日時のロケール追従書式です。
    private var dateFormatStyle: Date.FormatStyle {
        Date.FormatStyle(date: .numeric, time: .standard, locale: locale)
    }
}
#endif
