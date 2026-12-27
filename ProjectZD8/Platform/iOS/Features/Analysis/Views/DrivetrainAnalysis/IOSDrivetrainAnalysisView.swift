#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS 第 2 層「駆動・ミッション解析（#15）」の詳細画面ルートです。
struct IOSDrivetrainAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペースへの型付きアクション送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 現在表示中の算出根拠インスペクター項目です。
    @State private var selectedInspectorItem: DesignCalculationInspectorItem?
    /// ギア比・CVT 設定シートの表示状態です。
    @State private var isProfileSheetPresented = false

    /// 駆動・ミッション解析画面を生成します。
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

    /// 現在のスナップショットから構築した駆動・ミッション表示モデルです。
    private var presentation: DrivetrainAnalysisPresentation? {
        DrivetrainAnalysisPresentation.build(from: state)
    }

    /// 現在のスナップショットから構築した駆動・ミッション拡張表示モデルです。
    private var extendedPresentation: DrivetrainExtendedAnalysisPresentation? {
        state.snapshot.map(DrivetrainExtendedAnalysisPresentation.build(from:))
    }

    /// Tier 1 消費済みキー・要求を除外した駆動・ミッション Tier 2 動的表示モデルです。
    private var dynamicPresentation: AnalysisDynamicCategoryPresentation? {
        state.snapshot.map(DrivetrainExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from:))
    }

    /// 駆動・ミッション解析の各種別カード・電スロ・AT 油温・駆動系整備記録を描画します。
    ///
    /// 責務: Capability 駆動表示・算出根拠インスペクター・手動設定シートの接続を担います。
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
        .navigationTitle(Text(LocalizedStringKey("analysis.drivetrain.navigation.title")))
        .navigationBarTitleDisplayMode(.large)
        .sheet(item: $selectedInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .sheet(isPresented: $isProfileSheetPresented) {
            IOSDrivetrainAnalysisProfileSheet(
                initialProfile: state.vehicleProfile?.analysisPreferences?.transmissionProfile,
                isSaving: state.isSavingPreferences,
                failureKey: state.preferencesFailureKey,
                onSave: { profile in
                    send(.transmissionProfileUpdated(profile))
                },
                onDismissError: {
                    send(.preferencesErrorDismissed)
                }
            )
        }
        .accessibilityIdentifier("ios-drivetrain-analysis-view")
    }

    /// プレゼンテーションモデルに基づく各解析セクションカード群を構築します。
    ///
    /// 責務: 適用種別および Capability に応じて有段・CVT・電スロ・AT 油温・整備記録を配置します。
    @ViewBuilder
    private func contentCards(for presentation: DrivetrainAnalysisPresentation) -> some View {
        IOSDrivetrainAnalysisModeCard(
            section: presentation.transmissionModeSection,
            sessionCount: presentation.sessionCount,
            onOpenSettings: { isProfileSheetPresented = true },
            onDismissError: { send(.preferencesErrorDismissed) },
            onOpenInspector: {
                openInspector(presentation.transmissionModeSection.inspector, id: "drivetrain-mode")
            }
        )

        if let stepped = presentation.steppedSection {
            IOSDrivetrainAnalysisSteppedCard(
                section: stepped,
                onOpenInspector: { openInspector(stepped.inspector, id: "drivetrain-stepped") }
            )
        }

        if let cvt = presentation.cvtSection {
            IOSDrivetrainAnalysisCVTCard(
                section: cvt,
                onOpenInspector: { openInspector(cvt.inspector, id: "drivetrain-cvt") }
            )
        }

        if presentation.throttleResponseSection.isVisible {
            IOSDrivetrainAnalysisThrottleCard(
                section: presentation.throttleResponseSection,
                onOpenInspector: {
                    if let inspector = presentation.throttleResponseSection.inspector {
                        openInspector(inspector, id: "drivetrain-throttle")
                    }
                }
            )
        }

        if presentation.atfTemperatureSection.isVisible {
            IOSDrivetrainAnalysisATFCard(
                section: presentation.atfTemperatureSection,
                onOpenInspector: {
                    if let inspector = presentation.atfTemperatureSection.inspector {
                        openInspector(inspector, id: "drivetrain-atf")
                    }
                }
            )
        }

        extendedSections

        IOSDrivetrainAnalysisMaintenanceCard(section: presentation.maintenanceSection)
    }

    /// Tier 1 拡張診断カードおよび Tier 2 動的指標カードを表示対象時のみ配置します。
    ///
    /// 責務: 非表示時の不要なビュー構築を抑止し、macOS 側と対称の可視性ガードを適用します。
    @ViewBuilder
    private var extendedSections: some View {
        if let extendedPresentation, hasVisibleTier1(extendedPresentation) {
            IOSDrivetrainAnalysisExtendedCard(
                presentation: extendedPresentation,
                onInspect: { inspector, id in
                    openInspector(inspector, id: id)
                }
            )
        }

        if let dynamicPresentation, dynamicPresentation.isVisible {
            IOSAnalysisDynamicMetricsCard(
                presentation: dynamicPresentation,
                onInspect: { inspector in
                    openInspector(inspector, id: "drivetrain-dynamic")
                }
            )
        }
    }

    /// Tier 1 拡張診断カードが表示対象かを判定します。
    ///
    /// 責務: トルコン・離散状態・ライン圧の可視性を統合判定します。
    private func hasVisibleTier1(_ extendedPresentation: DrivetrainExtendedAnalysisPresentation) -> Bool {
        extendedPresentation.torqueConverterSection.isVisible
            || !extendedPresentation.visibleDiscreteMetrics.isEmpty
            || extendedPresentation.linePressureSection.isVisible
    }

    /// 解析スナップショット不在時の案内カードです。
    private var emptyStateCard: some View {
        DesignStatusNoticeRow(
            systemImage: "gearshape.2",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.drivetrain.empty.title",
            messageKey: "analysis.drivetrain.empty.message"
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
