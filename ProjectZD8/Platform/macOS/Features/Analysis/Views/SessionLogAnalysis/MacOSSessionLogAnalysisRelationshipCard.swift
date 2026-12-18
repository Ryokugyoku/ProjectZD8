#if os(macOS)
import Charts
import SwiftUI

/// macOS のセッション解析で代表 PID 組を近接時刻で対応付けた散布図を示すカードです。
struct MacOSSessionLogAnalysisRelationshipCard: View {
    /// 選べる PID 相関候補です。
    let relationships: [SessionPIDRelationship]
    /// 散布図へ表示する PID 組の選択です。
    @Binding var selectedRelationshipID: String?
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 選択 PID 組の散布図、または相関候補が無い時の案内を表示します。
    ///
    /// 責務: 選択中または先頭の PID 相関候補を、選択メニュー・読み方の案内・散布図の Content Card へ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        if let relationship = selectedRelationship {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text("analysis.relationship.title")
                        .font(DesignTypographyTokens.sectionTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("analysis.relationship.subtitle")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }

                Picker("analysis.relationship.pair", selection: $selectedRelationshipID) {
                    ForEach(relationships) { item in
                        Text(verbatim: formatter.relationshipName(item)).tag(Optional(item.id))
                    }
                }

                relationshipGuide(relationship, formatter: formatter)

                if let modelCode = relationship.xSeries.vehicleModelCode ?? relationship.ySeries.vehicleModelCode {
                    VehicleModelBadge(modelCode: modelCode)
                }

                scatterChart(relationship, formatter: formatter)
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else {
            ContentUnavailableView(
                "analysis.relationship.empty.title",
                systemImage: "chart.dots.scatter",
                description: Text("analysis.relationship.empty.body")
            )
            .frame(maxWidth: .infinity, minHeight: MacOSRouteAnalysisMetrics.singleChartMinHeight)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// 現在選択中または先頭の散布図系列です。
    private var selectedRelationship: SessionPIDRelationship? {
        relationships.first(where: { $0.id == selectedRelationshipID }) ?? relationships.first
    }

    /// 選択中の散布図について共通の読み方と PID 組固有の観察目的を表示します。
    ///
    /// 責務: 共通の見方と選択 PID 組固有の観察ポイントを案内カードとして描画します。
    private func relationshipGuide(
        _ relationship: SessionPIDRelationship,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Label("analysis.relationship.guide.title", systemImage: "info.circle.fill")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text("analysis.relationship.guide.common")
                .fixedSize(horizontal: false, vertical: true)
            Text(LocalizedStringKey(formatter.relationshipGuideKey(relationship)))
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
    }

    /// 2 軸 PID 相関の散布図を描画します。
    ///
    /// 責務: 相関候補の点群をシアン系の散布図として描画します。
    private func scatterChart(
        _ relationship: SessionPIDRelationship,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        let xTitle = formatter.seriesName(relationship.xSeries)
        let yTitle = formatter.seriesName(relationship.ySeries)
        return Chart(relationship.points) { point in
            PointMark(
                x: .value(xTitle, point.x),
                y: .value(yTitle, point.y)
            )
            .foregroundStyle(DesignColorTokens.accentCyan.opacity(0.75))
        }
        .chartXAxisLabel(relationship.xSeries.unit)
        .chartYAxisLabel(relationship.ySeries.unit)
        .frame(minHeight: MacOSRouteAnalysisMetrics.singleChartMinHeight)
    }
}
#endif
