#if os(macOS)
import SwiftUI

/// macOS 熱マネジメント解析画面（#14）の Tier 1 拡張 5 指標カードです。
///
/// 触媒・MT/デフ油温・インタークーラー出口・DPF・冷却ファンを Capability 駆動で描画し、
/// AT 油温（#15 正本）は表示しません。0 件時はカード全体を描画しません。
struct MacOSThermalAnalysisExtendedCard: View {
    /// 熱マネジメント拡張診断の純粋プレゼンテーションモデルです。
    let presentation: ThermalExtendedAnalysisPresentation

    /// 表示対象の拡張指標が 1 件以上ある場合のみカードを描画します。
    ///
    /// 責務: 0 件時は非表示とし、対象指標を 2 列グリッド・シアン基調・等幅数字で配置します。
    var body: some View {
        let metrics = presentation.visibleMetrics
        if !metrics.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                headerRow(metrics: metrics)
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 380), spacing: DesignSpacingTokens.sm)],
                    spacing: DesignSpacingTokens.sm
                ) {
                    ForEach(metrics) { metric in
                        ThermalExtendedMetricTile(metric: metric)
                    }
                }
            }
            .padding(MacOSAnalysisMetrics.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-thermal-extended-card")
        }
    }

    /// セクション見出しと右上 `ⓘ` ボタン行を構築します。
    ///
    /// 責務: 熱拡張セクションタイトルと代表指標の算出根拠ポップオーバーを配置します。
    private func headerRow(metrics: [ThermalExtendedAnalysisPresentation.ExtendedMetricCard]) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Label(LocalizedStringKey(presentation.sectionTitleKey), systemImage: "thermometer.medium")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if let primaryInspector = metrics.compactMap(\.inspector).first {
                ThermalExtendedInspectorButton(
                    inspector: primaryInspector,
                    id: "thermal-extended-header"
                )
            }
        }
    }
}

/// 熱マネジメント Tier 1 拡張指標 1 件分のカードタイルです。
private struct ThermalExtendedMetricTile: View {
    /// 表示対象の拡張指標モデルです。
    let metric: ThermalExtendedAnalysisPresentation.ExtendedMetricCard

    /// 指標タイトル・状態バッジ・統計値 4 項目・メタ情報・個別 `ⓘ` を描画します。
    ///
    /// 責務: 未観測時はグレーバッジ＋`"--"`、観測時は中央値/95%点/最大値/最新値とサンプル情報を表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            tileHeader
            HStack(spacing: DesignSpacingTokens.md) {
                statCell("analysis.phase4.thermal.extended.median", value: metric.medianText)
                statCell("analysis.phase4.thermal.extended.p95", value: metric.p95Text)
                statCell("analysis.phase4.thermal.extended.peak", value: metric.maxText, emphasized: metric.hasData)
                statCell("analysis.phase4.thermal.extended.latest", value: metric.latestText)
            }
            footerRow
            if let note = metric.samplingNote, !note.isEmpty {
                Text(verbatim: note)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.backgroundGrouped,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// 指標タイトル・未観測バッジ・改訂ピル・個別 `ⓘ` ボタン行です。
    private var tileHeader: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(metric.titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
            if !metric.hasData, let statusKey = metric.statusKey {
                DesignStatusCapsuleBadge(
                    titleKey: statusKey,
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.backgroundElevated
                )
            }
            if let revision = metric.definitionRevisionText {
                Text(verbatim: revision)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
                    .padding(.horizontal, DesignSpacingTokens.xs)
                    .padding(.vertical, 1)
                    .background(DesignColorTokens.accentCyan.opacity(0.14), in: Capsule())
            }
            Spacer(minLength: 0)
            if let inspector = metric.inspector {
                ThermalExtendedInspectorButton(
                    inspector: inspector,
                    id: "thermal-extended-\(metric.id)"
                )
            }
        }
    }

    /// サンプル数・実測中央間隔・定義由来のフッター行です。
    private var footerRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: metric.sampleCountText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textTertiary)
            if let gapText = metric.medianGapText {
                Text(verbatim: "• \(gapText)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            if let originKey = metric.originKindKey {
                Text(LocalizedStringKey(originKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    /// 指標内の統計ラベルと等幅値セルを構築します。
    ///
    /// 責務: ラベル（`LocalizedStringKey`）と等幅数字の値を縦並び表示します。
    private func statCell(_ labelKey: String, value: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(LocalizedStringKey(labelKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
            Text(verbatim: value)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(emphasized ? DesignColorTokens.accentCyan : DesignColorTokens.textPrimary)
                .lineLimit(1)
        }
    }
}

/// 熱マネジメント拡張カード共通の算出根拠 `ⓘ` ボタンです。
private struct ThermalExtendedInspectorButton: View {
    /// 表示する算出根拠プレゼンテーションです。
    let inspector: AnalysisCalculationInspectorPresentation
    /// インスペクター識別子です。
    let id: String
    /// ポップオーバー表示状態です。
    @State private var isPresented = false

    /// `ⓘ` ボタンと計算根拠ポップオーバーを描画します。
    ///
    /// 責務: 押下時に `DesignCalculationInspectorPopover` を開きます。
    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(
                    width: MacOSAnalysisMetrics.inspectorButtonSize,
                    height: MacOSAnalysisMetrics.inspectorButtonSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityLabel(Text(LocalizedStringKey("analysis.inspector.toggle")))
        .accessibilityIdentifier("macos-thermal-inspector-\(id)")
        .popover(isPresented: $isPresented, arrowEdge: .trailing) {
            DesignCalculationInspectorPopover(
                item: MacOSAnalysisInspectorAdapter.makeItem(from: inspector, id: id),
                onClose: { isPresented = false }
            )
        }
    }
}
#endif
