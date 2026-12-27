#if os(iOS)
import SwiftUI

/// iOS 第 2 層「走行・ドライビング解析（#16）」の詳細画面ルートです。
struct IOSDrivingAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペースへの型付きアクション送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 現在表示中の算出根拠インスペクター項目です。
    @State private var selectedInspectorItem: DesignCalculationInspectorItem?

    /// 走行・ドライビング解析画面を生成します。
    ///
    /// 責務: 共通ワークスペース状態とアクション送出クロージャを保持します。
    /// - Parameters:
    ///   - state: 解析ワークスペースの現在状態。
    ///   - send: ワークスペースアクション送出クロージャ。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.state = state
        self.send = send
    }

    /// 現在のスナップショットから構築した走行・ドライビング表示モデルです。
    private var presentation: DrivingAnalysisPresentation? {
        state.snapshot.map(DrivingAnalysisPresentation.build(from:))
    }

    /// 現在のスナップショットから構築したシャシー・運動ダイナミクス拡張表示モデルです。
    private var chassisPresentation: DrivingExtendedAnalysisPresentation? {
        state.snapshot.map(DrivingExtendedAnalysisPresentation.build(from:))
    }

    /// Tier 1 シャシー拡張で消費済みの指標を除外した走行・ドライビング Tier 2 動的表示モデルです。
    private var dynamicPresentation: AnalysisDynamicCategoryPresentation? {
        state.snapshot.map(DrivingExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from:))
    }

    /// 気象コンテキスト・シビアコンディション・理論燃費ウォーターフォール・運転スタイル・交通規制を描画します。
    ///
    /// 責務: 5 セクションのカード配置および算出根拠 `ⓘ` シートの提示を担います。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: IOSAnalysisMetrics.sectionSpacing) {
                if let presentation {
                    contentCards(for: presentation)
                } else {
                    emptyStateCard
                }
            }
            .padding(.horizontal, IOSAnalysisMetrics.horizontalPadding)
            .padding(.vertical, DesignSpacingTokens.md)
        }
        .refreshable {
            send(.refreshRequested)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle(Text(LocalizedStringKey("analysis.driving.navigation.title")))
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $selectedInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .accessibilityIdentifier("ios-driving-analysis-view")
    }

    /// プレゼンテーションモデルに基づく 5 解析カード群を構築します。
    ///
    /// 責務: Capability 判定に従い理論燃費ウォーターフォールを条件表示し、各カードの `ⓘ` 操作を接続します。
    @ViewBuilder
    private func contentCards(for presentation: DrivingAnalysisPresentation) -> some View {
        IOSDrivingAnalysisWeatherCard(presentation: presentation)

        IOSDrivingAnalysisSevereCard(
            section: presentation.severeConditionSection,
            onOpenInspector: {
                openInspector(presentation.severeConditionSection.inspector, id: "driving-severe")
            }
        )

        if presentation.fuelWaterfallSection.isVisible {
            IOSDrivingAnalysisWaterfallCard(
                section: presentation.fuelWaterfallSection,
                onOpenInspector: {
                    if let inspector = presentation.fuelWaterfallSection.inspector {
                        openInspector(inspector, id: "driving-waterfall")
                    }
                }
            )
        }

        IOSDrivingAnalysisStyleCard(
            section: presentation.drivingStyleSection,
            onOpenInspector: {
                openInspector(presentation.drivingStyleSection.inspector, id: "driving-style")
            }
        )

        if let chassisPresentation, chassisPresentation.isVisible {
            IOSDrivingAnalysisChassisCard(
                presentation: chassisPresentation,
                onInspect: { inspector, id in
                    openInspector(inspector, id: id)
                }
            )
        }

        if let dynamicPresentation, dynamicPresentation.isVisible {
            IOSAnalysisDynamicMetricsCard(
                presentation: dynamicPresentation,
                onInspect: { inspector in
                    openInspector(inspector, id: "driving-dynamic")
                }
            )
        }

        IOSDrivingAnalysisRegulationCard(
            section: presentation.roadRegulationSection,
            onOpenInspector: {
                openInspector(presentation.roadRegulationSection.inspector, id: "driving-regulation")
            }
        )
    }

    /// 解析スナップショット不在時の案内カードです。
    private var emptyStateCard: some View {
        DesignStatusNoticeRow(
            systemImage: "road.lanes",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.driving.empty.title",
            messageKey: "analysis.driving.empty.message"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 算出根拠プレゼンテーションを汎用インスペクターデータへ変換してシート表示します。
    ///
    /// 責務: `IOSAnalysisInspectorAdapter` を経由してインスペクターシートを開きます。
    private func openInspector(
        _ inspector: AnalysisCalculationInspectorPresentation,
        id: String
    ) {
        selectedInspectorItem = IOSAnalysisInspectorAdapter.makeItem(from: inspector, id: id)
    }
}
#endif
