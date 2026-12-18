#if os(macOS)
import SwiftUI

/// macOS の解析の「ルート」表示で、線の色の凡例（色見本と範囲の文字）を横に折り返して並べます。
struct MacOSSessionLogAnalysisRouteLegend: View {
    /// 凡例の項目（表示順）です。
    let entries: [RouteAnalysisLegendEntry]

    /// 凡例を描画します。
    ///
    /// 責務: 見出しの下に、色見本と範囲テキストの組を幅に合わせて折り返して並べます。項目が無ければ何も描きません。
    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                Text("analysis.route.legend.title")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                LazyVGrid(columns: columns, alignment: .leading, spacing: DesignSpacingTokens.sm) {
                    ForEach(entries) { entry in
                        item(entry)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 幅に合わせて列数が変わる格子の列定義です。
    private var columns: [GridItem] {
        [
            GridItem(
                .adaptive(minimum: MacOSRouteAnalysisMetrics.legendItemMinWidth),
                spacing: DesignSpacingTokens.sm,
                alignment: .leading
            )
        ]
    }

    /// 値なしの色見本の破線スタイルです。
    private var dashedStroke: StrokeStyle {
        StrokeStyle(
            lineWidth: MacOSRouteAnalysisMetrics.legendSwatchHeight / 2,
            dash: MacOSRouteAnalysisMetrics.legendSwatchDashPattern
        )
    }

    /// 凡例の 1 項目を作ります。
    ///
    /// 責務: 分類の色見本（値なしは破線）と等幅数字対応の範囲文字またはローカライズキーを横に並べます。
    /// - Parameter entry: 凡例の項目。
    /// - Returns: 項目の View。
    private func item(_ entry: RouteAnalysisLegendEntry) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            swatch(entry.category)
            legendText(for: entry)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// 凡例項目のテキストを描画します。
    ///
    /// 責務: `textKey` が指定されている場合は `LocalizedStringKey` で解決し、それ以外は `text` をそのまま描画します。
    /// - Parameter entry: 凡例の項目。
    /// - Returns: テキスト View。
    @ViewBuilder
    private func legendText(for entry: RouteAnalysisLegendEntry) -> some View {
        if let textKey = entry.textKey {
            Text(LocalizedStringKey(textKey))
        } else {
            Text(verbatim: entry.text)
        }
    }

    /// 分類の色見本を作ります。
    ///
    /// 責務: 破線の分類は線の色の破線、それ以外は塗りつぶしたカプセルを描きます。
    /// - Parameter category: 色の分類。
    /// - Returns: 色見本の View。
    private func swatch(_ category: RouteAnalysisColorCategory) -> some View {
        Group {
            if category.isDashed {
                Capsule().stroke(category.color, style: dashedStroke)
            } else {
                Capsule().fill(category.color)
            }
        }
        .frame(
            width: MacOSRouteAnalysisMetrics.legendSwatchWidth,
            height: MacOSRouteAnalysisMetrics.legendSwatchHeight
        )
        .accessibilityHidden(true)
    }
}
#endif
