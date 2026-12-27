#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の第 2 層「エンジン解析（#13）」詳細画面です。
struct IOSEngineAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペースへ操作を送出するクロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 現在表示中の算出根拠 `ⓘ` シート項目です。
    @State private var activeInspectorItem: DesignCalculationInspectorItem?

    /// エンジン解析詳細画面を生成します。
    ///
    /// 責務: 共通ワークスペース状態と操作クロージャを保持します。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.state = state
        self.send = send
    }

    /// スナップショット有無に応じたエンジン詳細コンテンツと `ⓘ` シートを描画します。
    ///
    /// 責務: Capability 駆動表示の 5 サブカードとエンジン系整備分離セクションを整列配置します。
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: IOSAnalysisMetrics.sectionSpacing) {
                if let snapshot = state.snapshot {
                    loadedContent(snapshot: snapshot)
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
        .navigationTitle("analysis.hub.system.engine.title")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $activeInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-engine-analysis")
    }

    /// スナップショット構築済みの詳細セクション群です。
    ///
    /// 責務: ヘッダー・Capability 駆動 5 カード・Tier 1 拡張・Tier 2 動的指標・エンジン整備セクションを順次配置します。
    @ViewBuilder
    private func loadedContent(snapshot: AnalysisWorkspaceSnapshot) -> some View {
        let presentation = EngineAnalysisPresentation.build(from: snapshot, vehicleProfile: state.vehicleProfile)
        let extendedPresentation = EngineExtendedAnalysisPresentation.build(from: snapshot)
        headerCard(presentation: presentation)

        if presentation.ltftSection.isVisible {
            IOSEngineAnalysisLTFTCard(
                section: presentation.ltftSection,
                ltftData: snapshot.engineCombustion.ltftAirDensity,
                send: send,
                onInspect: presentInspector(id: "engine.ltft")
            )
        }
        if presentation.warmIdleSection.isVisible {
            IOSEngineAnalysisWarmIdleCard(
                section: presentation.warmIdleSection,
                onInspect: presentInspector(id: "engine.warm_idle")
            )
        }
        if presentation.decelerationVacuumSection.isVisible {
            IOSEngineAnalysisDecelVacuumCard(
                section: presentation.decelerationVacuumSection,
                onInspect: presentInspector(id: "engine.decel_vacuum")
            )
        }
        if presentation.ignitionMarginSection.isVisible {
            IOSEngineAnalysisIgnitionCard(
                section: presentation.ignitionMarginSection,
                ignitionData: snapshot.engineCombustion.ignitionMargin,
                onInspect: presentInspector(id: "engine.ignition_margin")
            )
        }
        if presentation.oxygenSensorSection.isVisible {
            IOSEngineAnalysisO2Card(
                section: presentation.oxygenSensorSection,
                onInspect: presentInspector(id: "engine.o2_fluctuation")
            )
        }
        extendedSections(extendedPresentation)
        if !presentation.hasAnyVisibleTelemetrySection && !extendedPresentation.hasAnyVisibleSection {
            emptyTelemetryCard
        }

        IOSEngineAnalysisMaintenanceCard(section: presentation.maintenanceSection)
    }

    /// Tier 1 拡張診断カードおよび Tier 2 動的指標カードを表示対象時のみ配置します。
    ///
    /// 責務: 非表示時の不要なビュー構築を抑止し、macOS 側と対称の可視性ガードを適用します。
    @ViewBuilder
    private func extendedSections(_ extendedPresentation: EngineExtendedAnalysisPresentation) -> some View {
        if hasVisibleTier1(extendedPresentation) {
            IOSEngineAnalysisExtendedCard(
                presentation: extendedPresentation,
                onInspect: presentInspector(id: "engine.extended")
            )
        }
        if extendedPresentation.dynamicMetricsSection.isVisible {
            IOSAnalysisDynamicMetricsCard(
                section: extendedPresentation.dynamicMetricsSection,
                onInspect: presentInspector(id: "engine.dynamic")
            )
        }
    }

    /// Tier 1 拡張診断カードがいずれかのサブセクションで表示対象かを判定します。
    ///
    /// 責務: VVT・ノック・ラフネス・失火・燃圧/トルクの可視性を統合判定します。
    private func hasVisibleTier1(_ extendedPresentation: EngineExtendedAnalysisPresentation) -> Bool {
        extendedPresentation.vvtSection.isVisible
            || extendedPresentation.knockSection.isVisible
            || extendedPresentation.roughnessSection.isVisible
            || extendedPresentation.misfireSection.isVisible
            || extendedPresentation.fuelTorqueSection.isVisible
    }

    /// 車両名・任意エンジン型式・解析セッション件数ヘッダーです。
    ///
    /// 責務: エンジン型式未入力時はチップを非表示とし、対象セッション件数を示します。
    private func headerCard(presentation: EngineAnalysisPresentation) -> some View {
        HStack(alignment: .center, spacing: IOSAnalysisMetrics.cardSpacing) {
            Image(systemName: "engine.combustion")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                if !presentation.vehicleName.isEmpty {
                    Text(verbatim: presentation.vehicleName)
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                if presentation.shouldShowEngineModel, let engineModel = presentation.engineModelDisplay {
                    Text(verbatim: engineModel)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                        .padding(.horizontal, DesignSpacingTokens.sm)
                        .padding(.vertical, 2)
                        .background(
                            DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity),
                            in: Capsule()
                        )
                }
            }
            Spacer(minLength: 0)
            Text(verbatim: "\(presentation.analyzedSessionCount)")
                .designNumericFont(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 対応 PID や実測データが未取得の場合の案内カードです。
    private var emptyTelemetryCard: some View {
        ContentUnavailableView(
            "analysis.engine.empty_telemetry.title",
            systemImage: "engine.combustion",
            description: Text("analysis.engine.empty_telemetry.body")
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
    /// 責務: 各カードから渡された純粋インスペクター項目を `DesignCalculationInspectorSheet` へ橋渡しします。
    private func presentInspector(id: String) -> (AnalysisCalculationInspectorPresentation) -> Void {
        { presentation in
            activeInspectorItem = IOSAnalysisInspectorAdapter.makeItem(from: presentation, id: id)
        }
    }
}
#endif
