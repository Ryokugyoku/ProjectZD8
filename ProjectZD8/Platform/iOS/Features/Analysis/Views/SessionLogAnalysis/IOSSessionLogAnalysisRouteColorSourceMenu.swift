#if os(iOS)
import SwiftUI

/// iPhone の解析の「ルート」の表示で、色分けの指標をメニューで切り替え、選べない指標を案内します。
struct IOSSessionLogAnalysisRouteColorSourceMenu: View {
    /// 選択肢・選択・選べない案内です。
    let content: RouteAnalysisColorSourceMenuContent
    /// 色分けの元の選択を送出します。
    let onSelect: (RouteAnalysisColorSource) -> Void

    /// メニューと、選べない指標の案内を描画します。
    ///
    /// 責務: 選べない指標も disabled で並べたメニューを置き、その下に選べない理由と指標名を小さな文字で添えます。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.legendSpacing) {
            Menu {
                ForEach(content.options) { option in
                    Button { onSelect(option.source) } label: { optionLabel(option) }
                        .disabled(!option.isEnabled)
                }
            } label: {
                menuLabel
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-analysis-route-color-source")
            if !content.unavailableGroups.isEmpty {
                unavailableNotes(groups: content.unavailableGroups)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// メニューの見出しです。
    private var menuLabel: some View {
        HStack(spacing: IOSRouteAnalysisMetrics.legendSpacing) {
            Text("analysis.route.color_source")
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            if let titleKey = content.selectedTitleKey {
                Text(LocalizedStringKey(titleKey))
                    .fontWeight(.semibold)
            }
            Image(systemName: "chevron.up.chevron.down")
                .imageScale(.small)
                .accessibilityHidden(true)
        }
        .font(DesignTypographyTokens.subheadline)
    }

    /// メニューの 1 項目の見出しを作ります。
    ///
    /// 責務: 選んでいる項目だけ印を付けて名前を描きます。
    /// - Parameter option: 色分けの元の選択肢。
    /// - Returns: 項目の見出し。
    @ViewBuilder
    private func optionLabel(_ option: RouteAnalysisColorSourceOption) -> some View {
        if content.isSelected(option) {
            Label(LocalizedStringKey(option.titleKey), systemImage: "checkmark")
        } else {
            Text(LocalizedStringKey(option.titleKey))
        }
    }

    /// 選べない指標の案内を理由キーごとに分けて作ります。
    ///
    /// 責務: 理由の文言ごとに見出しを出し、該当する指標の名前だけをその下に並べます。
    /// - Parameter groups: 理由キーごとの選べない指標グループ。
    /// - Returns: 案内の View。
    private func unavailableNotes(groups: [RouteAnalysisColorSourceMenuContent.UnavailableGroup]) -> some View {
        VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.legendSpacing) {
            ForEach(groups, id: \.reasonKey) { group in
                VStack(alignment: .leading, spacing: IOSRouteAnalysisMetrics.noticeSpacing) {
                    Text(LocalizedStringKey(group.reasonKey))
                    ForEach(group.titleKeys, id: \.self) { titleKey in
                        Label(LocalizedStringKey(titleKey), systemImage: "minus.circle")
                    }
                }
            }
        }
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
#endif
