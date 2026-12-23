#if os(iOS)
import SwiftUI

/// iOS 第 2 層「電装・ヘルス解析（#17）」の詳細画面ルートです。
struct IOSElectricalAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペースへの型付きアクション送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 現在表示中の算出根拠インスペクター項目です。
    @State private var selectedInspectorItem: DesignCalculationInspectorItem?

    /// 電装・ヘルス解析画面を生成します。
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

    /// 現在のスナップショットから構築した電装・ヘルス表示モデルです。
    private var presentation: ElectricalAnalysisPresentation? {
        state.snapshot.map(ElectricalAnalysisPresentation.build(from:))
    }

    /// ECU 電圧 3 ライン・始動/充電切り分け・充電収支・MIL 記録・電装系整備記録を描画します。
    ///
    /// 責務: Capability 駆動表示制御および算出根拠 `ⓘ` シートの接続を担います。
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
        .navigationTitle(Text(LocalizedStringKey("analysis.electrical.navigation.title")))
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $selectedInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .accessibilityIdentifier("ios-electrical-analysis-view")
    }

    /// プレゼンテーションモデルに基づく各解析カード群を構築します。
    ///
    /// 責務: PID 対応有無に応じたセクション表示と整備ドメイン分離表示を配置します。
    @ViewBuilder
    private func contentCards(for presentation: ElectricalAnalysisPresentation) -> some View {
        if !presentation.hasAnyVisibleTelemetrySection {
            telemetryUnsupportedCard
        }
        if presentation.voltageTrendSection.isVisible {
            IOSElectricalAnalysisVoltageTrendCard(
                section: presentation.voltageTrendSection,
                onOpenInspector: {
                    openInspector(presentation.voltageTrendSection.inspector, id: "electrical-voltage")
                }
            )
        }
        if presentation.sourceIsolationSection.isVisible {
            IOSElectricalAnalysisSourceIsolationCard(
                section: presentation.sourceIsolationSection,
                onOpenInspector: {
                    openInspector(presentation.sourceIsolationSection.inspector, id: "electrical-isolation")
                }
            )
        }
        if presentation.chargingBalanceSection.isVisible {
            IOSElectricalAnalysisChargingBalanceCard(
                section: presentation.chargingBalanceSection,
                onOpenInspector: {
                    openInspector(presentation.chargingBalanceSection.inspector, id: "electrical-balance")
                }
            )
        }
        if presentation.diagnosticDistanceSection.isVisible {
            IOSElectricalAnalysisDiagnosticCard(
                section: presentation.diagnosticDistanceSection,
                onOpenInspector: {
                    openInspector(presentation.diagnosticDistanceSection.inspector, id: "electrical-diagnostic")
                }
            )
        }
        IOSElectricalAnalysisMaintenanceCard(section: presentation.maintenanceSection)
    }

    /// 対象電装系 PID が未対応・未取得時の案内カードです。
    private var telemetryUnsupportedCard: some View {
        DesignStatusNoticeRow(
            systemImage: "bolt.batteryblock",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.electrical.unsupported.title",
            messageKey: "analysis.electrical.unsupported.message"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 解析スナップショット不在時の案内カードです。
    private var emptyStateCard: some View {
        DesignStatusNoticeRow(
            systemImage: "bolt.batteryblock",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.electrical.empty.title",
            messageKey: "analysis.electrical.empty.message"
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
