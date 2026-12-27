#if os(iOS)
import SwiftUI

/// iPhone の第 2 層「熱マネジメント解析（#14）」詳細画面です。
struct IOSThermalAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペースへ操作を送出するクロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 現在表示中の算出根拠 `ⓘ` シート項目です。
    @State private var activeInspectorItem: DesignCalculationInspectorItem?
    /// オイル耐熱しきい値編集シートの表示状態です。
    @State private var isThresholdSheetPresented = false

    /// 熱マネジメント詳細画面を生成します。
    ///
    /// 責務: 共通ワークスペース状態と操作クロージャを保持します。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.state = state
        self.send = send
    }

    /// 熱マネジメント詳細の各種観察カード・しきい値編集シート・`ⓘ` シートを描画します。
    ///
    /// 責務: プリセット設定表示・油温熱負荷・未暖気・冷却リカバリー・巡航水温・熱系整備を整列配置します。
    var body: some View {
        let presentation = ThermalAnalysisPresentation.build(from: state)
        let extendedPresentation = state.snapshot.map { ThermalExtendedAnalysisPresentation.build(from: $0) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: IOSAnalysisMetrics.sectionSpacing) {
                if let presentation {
                    loadedContent(presentation: presentation, extendedPresentation: extendedPresentation)
                } else if state.phase == .loading {
                    loadingCard
                } else {
                    emptySnapshotCard
                }
            }
            .padding(.horizontal, IOSAnalysisMetrics.horizontalPadding)
            .padding(.top, DesignSpacingTokens.sm)
            .padding(.bottom, DesignSpacingTokens.xl)
        }
        .refreshable {
            send(.refreshRequested)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("analysis.hub.system.thermalManagement.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .sheet(isPresented: $isThresholdSheetPresented) {
            if let currentPresentation = ThermalAnalysisPresentation.build(from: state) {
                IOSThermalAnalysisOilThresholdSheet(
                    configuration: currentPresentation.oilThresholdConfiguration,
                    send: send
                )
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-thermal-analysis")
    }

    /// 構築済み `ThermalAnalysisPresentation` の詳細カード群です。
    ///
    /// 責務: しきい値カード・Capability 駆動 4 カード・Tier 1 拡張・Tier 2 動的指標・熱系整備分離カードを配置します。
    @ViewBuilder
    private func loadedContent(
        presentation: ThermalAnalysisPresentation,
        extendedPresentation: ThermalExtendedAnalysisPresentation?
    ) -> some View {
        IOSThermalAnalysisThresholdCard(
            configuration: presentation.oilThresholdConfiguration,
            analyzedSessionCount: presentation.analyzedSessionCount,
            send: send,
            onEdit: { isThresholdSheetPresented = true }
        )

        if presentation.oilThermalLoadSection.isVisible {
            IOSThermalAnalysisOilLoadCard(
                section: presentation.oilThermalLoadSection,
                onInspect: presentInspector(id: "thermal.oil_load")
            )
        }
        if presentation.coldRunStressSection.isVisible {
            IOSThermalAnalysisColdRunCard(
                section: presentation.coldRunStressSection,
                onInspect: presentInspector(id: "thermal.cold_run")
            )
        }
        if presentation.coolingRecoverySection.isVisible {
            IOSThermalAnalysisCoolingRecoveryCard(
                section: presentation.coolingRecoverySection,
                onInspect: presentInspector(id: "thermal.cooling_recovery")
            )
        }
        if presentation.cruiseCoolantSection.isVisible {
            IOSThermalAnalysisCruiseCoolantCard(
                section: presentation.cruiseCoolantSection,
                onInspect: presentInspector(id: "thermal.cruise_coolant")
            )
        }
        extendedSections(presentation: presentation, extendedPresentation: extendedPresentation)

        IOSThermalAnalysisMaintenanceCard(section: presentation.maintenanceSection)
    }

    /// Tier 1 拡張診断カード・Tier 2 動的指標カードおよびデータ不足案内を配置します。
    ///
    /// 責務: 非表示時の不要なビュー構築を抑止し、macOS 側と対称の可視性ガードを適用します。
    @ViewBuilder
    private func extendedSections(
        presentation: ThermalAnalysisPresentation,
        extendedPresentation: ThermalExtendedAnalysisPresentation?
    ) -> some View {
        if let extendedPresentation {
            if !extendedPresentation.visibleMetrics.isEmpty {
                IOSThermalAnalysisExtendedCard(
                    presentation: extendedPresentation,
                    onInspect: presentInspector(id: "thermal.extended")
                )
            }
            if extendedPresentation.dynamicMetricsSection.isVisible {
                IOSAnalysisDynamicMetricsCard(
                    section: extendedPresentation.dynamicMetricsSection,
                    onInspect: presentInspector(id: "thermal.dynamic")
                )
            }
        }
        if !presentation.hasAnyVisibleTelemetrySection && !(extendedPresentation?.hasAnyVisibleSection ?? false) {
            emptyTelemetryCard
        }
    }

    /// 対応 PID 未取得時の空状態カードです。
    private var emptyTelemetryCard: some View {
        ContentUnavailableView(
            "analysis.thermal.empty_telemetry.title",
            systemImage: "thermometer.medium",
            description: Text("analysis.thermal.empty_telemetry.body")
        )
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, minHeight: IOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// スナップショット未構築時の待機カードです。
    private var emptySnapshotCard: some View {
        ContentUnavailableView(
            "analysis.hub.empty.no_sessions",
            systemImage: "waveform.path.ecg"
        )
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, minHeight: IOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 初回読込中のカードです。
    private var loadingCard: some View {
        ProgressView("analysis.loading")
            .tint(DesignColorTokens.accentCyan)
            .frame(maxWidth: .infinity, minHeight: IOSAnalysisMetrics.statusMinHeight)
            .padding(IOSAnalysisMetrics.cardPadding)
            .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 指定 ID で算出根拠シートを開くクロージャを生成します。
    ///
    /// 責務: 各カードから渡されたインスペクター項目を `DesignCalculationInspectorSheet` へ渡します。
    private func presentInspector(id: String) -> (AnalysisCalculationInspectorPresentation) -> Void {
        { presentation in
            activeInspectorItem = IOSAnalysisInspectorAdapter.makeItem(from: presentation, id: id)
        }
    }
}
#endif
