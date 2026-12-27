#if os(macOS)
import SwiftUI

/// macOS 第 2 層「走行・ドライビング解析（#16）」のルートビューです。
struct MacOSDrivingAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 型付き操作を Application へ送出します。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 走行・ドライビング解析ルートビューを初期化します。
    ///
    /// 責務: ワークスペース状態と Action 送出クロージャを保持します。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.state = state
        self.send = send
    }

    /// 走行・ドライビング解析画面を描画します。
    ///
    /// 責務: スナップショット状態に応じて読込/空状態または走行解析 5 カード群を整列表示します。
    var body: some View {
        ScrollView {
            mainContent
                .padding(.horizontal, MacOSAnalysisMetrics.horizontalPadding)
                .padding(.vertical, DesignSpacingTokens.lg)
                .frame(maxWidth: MacOSAnalysisMetrics.pageMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle(Text(LocalizedStringKey("analysis.driving.navigation.title")))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-driving-analysis-view")
    }

    /// 状態に応じた本文を切り替えます。
    @ViewBuilder
    private var mainContent: some View {
        if let snapshot = state.snapshot {
            loadedContent(
                DrivingAnalysisPresentation.build(from: snapshot),
                extendedPresentation: DrivingExtendedAnalysisPresentation.build(from: snapshot),
                dynamicPresentation: DrivingExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from: snapshot)
            )
        } else if state.phase == .loading {
            loadingCard
        } else {
            emptyStateCard
        }
    }

    /// 読込完了時の走行・ドライビング解析カード群を構築します。
    ///
    /// 責務: 走行サマリー・気象・シビアコンディション・理論燃費・運転スタイル・シャシー拡張・Tier 2 動的指標・交通規制を配置します。
    private func loadedContent(
        _ presentation: DrivingAnalysisPresentation,
        extendedPresentation: DrivingExtendedAnalysisPresentation,
        dynamicPresentation: AnalysisDynamicCategoryPresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: MacOSAnalysisMetrics.sectionSpacing) {
            overviewStrip(presentation)

            MacOSDrivingAnalysisWeatherSummaryCard(summary: presentation.weatherContext)

            MacOSDrivingAnalysisSevereConditionCard(section: presentation.severeConditionSection)

            if presentation.fuelWaterfallSection.isVisible {
                MacOSDrivingAnalysisFuelWaterfallCard(section: presentation.fuelWaterfallSection)
            }

            MacOSDrivingAnalysisStyleCard(section: presentation.drivingStyleSection)

            if extendedPresentation.isVisible {
                MacOSDrivingAnalysisChassisCard(presentation: extendedPresentation)
            }

            if dynamicPresentation.isVisible {
                MacOSAnalysisDynamicMetricsCard(
                    presentation: dynamicPresentation,
                    accessibilityIdentifier: "macos-driving-dynamic-metrics-card"
                )
            }

            MacOSDrivingAnalysisRoadRegulationCard(section: presentation.roadRegulationSection)
        }
    }

    /// 対象セッション数・総走行距離・総走行時間のサマリー帯です。
    private func overviewStrip(_ presentation: DrivingAnalysisPresentation) -> some View {
        HStack(spacing: MacOSAnalysisMetrics.gridSpacing) {
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.overview.sessions",
                valueText: "\(presentation.sessionCount)"
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.overview.total_distance",
                valueText: presentation.totalDistanceText
            )
            DesignKeyValueMetricTile(
                titleKey: "analysis.driving.overview.total_duration",
                valueText: presentation.totalDurationText
            )
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// 読込中の案内カードです。
    private var loadingCard: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
            Text(LocalizedStringKey("analysis.driving.loading"))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding(MacOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// スナップショット未生成時の案内カードです。
    private var emptyStateCard: some View {
        ContentUnavailableView {
            Label(LocalizedStringKey("analysis.driving.navigation.title"), systemImage: "road.lanes")
        } description: {
            Text(LocalizedStringKey(state.failureKey ?? "analysis.driving.empty_state"))
        } actions: {
            Button(LocalizedStringKey("analysis.driving.action.refresh")) {
                send(.refreshRequested)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding(MacOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }
}
#endif
