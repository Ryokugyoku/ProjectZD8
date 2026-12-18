#if os(iOS)
import Charts
import SwiftUI

/// iPhone のセッション解析で代表 PID 組を近接時刻で対応付けた散布図を示すカードです。
struct IOSSessionLogAnalysisRelationshipCard: View {
    /// 選べる PID 相関候補です。
    let relationships: [SessionPIDRelationship]
    /// 散布図へ表示する PID 組の選択です。
    @Binding var selectedRelationshipID: String?
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale

    /// 選択 PID 組の散布図、または相関候補が無い時の案内を表示します。
    ///
    /// 責務: 選択中または先頭の PID 相関候補を、選択メニュー・読み方の案内・散布図のカードへ変換します。
    var body: some View {
        let formatter = SessionLogAnalysisTextFormatter(locale: locale)
        if let relationship = selectedRelationship {
            cardContent(relationship: relationship, formatter: formatter)
        } else {
            ContentUnavailableView(
                "analysis.relationship.empty.title",
                systemImage: "chart.dots.scatter",
                description: Text("analysis.relationship.empty.body")
            )
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentCard)
        }
    }

    /// 散布図カードの本体を構築します。
    ///
    /// 責務: 組選択メニュー・読み方ガイド・環境ロケール対応ラベル付き散布図を縦に配置します。
    /// - Parameters:
    ///   - relationship: 選択中の PID 相関候補。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: 相関カードの View。
    private func cardContent(
        relationship: SessionPIDRelationship,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("analysis.relationship.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("analysis.relationship.subtitle")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Picker("analysis.relationship.pair", selection: $selectedRelationshipID) {
                ForEach(relationships) { item in
                    Text(verbatim: formatter.relationshipName(item)).tag(Optional(item.id))
                }
            }
            .tint(DesignColorTokens.accentCyan)
            relationshipGuide(relationship, formatter: formatter)
            if let modelCode = relationship.xSeries.vehicleModelCode ?? relationship.ySeries.vehicleModelCode {
                VehicleModelBadge(modelCode: modelCode)
            }
            Chart(relationship.points) { point in
                PointMark(
                    x: .value(formatter.seriesName(relationship.xSeries), point.x),
                    y: .value(formatter.seriesName(relationship.ySeries), point.y)
                )
                .foregroundStyle(DesignColorTokens.accentCyan.opacity(0.75))
            }
            .chartXAxisLabel(relationship.xSeries.unit)
            .chartYAxisLabel(relationship.ySeries.unit)
            .frame(height: 240)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 現在選択中または先頭の散布図系列です。
    private var selectedRelationship: SessionPIDRelationship? {
        relationships.first(where: { $0.id == selectedRelationshipID }) ?? relationships.first
    }

    /// 選択中の散布図について共通の読み方と PID 組固有の観察目的を表示します。
    ///
    /// 責務: 1 件の PID 相関候補を誤診断を避ける利用解説へ変換します。
    /// - Parameters:
    ///   - relationship: 解説対象の PID 相関候補。
    ///   - formatter: ロケール適用済みの文字列整形器。
    /// - Returns: 散布点の読み方と選択組の観察目的を持つ案内表示。
    private func relationshipGuide(
        _ relationship: SessionPIDRelationship,
        formatter: SessionLogAnalysisTextFormatter
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Label("analysis.relationship.guide.title", systemImage: "info.circle.fill")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text("analysis.relationship.guide.common")
            Text(LocalizedStringKey(formatter.relationshipGuideKey(relationship)))
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.accentCyan.opacity(0.08),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
    }
}
#endif
