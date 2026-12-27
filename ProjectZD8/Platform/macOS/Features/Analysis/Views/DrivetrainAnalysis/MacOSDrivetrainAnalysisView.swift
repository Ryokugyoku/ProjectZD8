#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 第 2 層「駆動・ミッション解析（#15）」のルートビューです。
struct MacOSDrivetrainAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 型付き操作を Application へ送出します。
    let send: (AnalysisWorkspaceAction) -> Void
    /// トランスミッション/ギア比設定シートの表示状態です。
    @State private var isProfileSheetPresented = false

    /// 駆動・ミッション解析ルートビューを初期化します。
    ///
    /// 責務: ワークスペース状態と Action 送出クロージャを保持します。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.state = state
        self.send = send
    }

    /// 駆動・ミッション解析画面を描画します。
    ///
    /// 責務: スナップショット状態に応じて読込/空状態または各解析カード群と設定シートを描画します。
    var body: some View {
        ScrollView {
            mainContent
                .padding(.horizontal, MacOSAnalysisMetrics.horizontalPadding)
                .padding(.vertical, DesignSpacingTokens.lg)
                .frame(maxWidth: MacOSAnalysisMetrics.pageMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle(Text(LocalizedStringKey("analysis.drivetrain.navigation.title")))
        .sheet(isPresented: $isProfileSheetPresented) {
            MacOSDrivetrainAnalysisProfileSheet(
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-drivetrain-analysis-view")
    }

    /// 状態に応じた本文を切り替えます。
    @ViewBuilder
    private var mainContent: some View {
        if let snapshot = state.snapshot,
           let presentation = DrivetrainAnalysisPresentation.build(from: state) {
            loadedContent(
                presentation,
                extendedPresentation: DrivetrainExtendedAnalysisPresentation.build(from: snapshot),
                dynamicPresentation: DrivetrainExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from: snapshot)
            )
        } else if state.phase == .loading {
            loadingCard
        } else {
            emptyStateCard
        }
    }

    /// 読込完了時の駆動・ミッション解析カード群を構築します。
    ///
    /// 責務: 判定モード・有段/CVT・電スロ・AT 油温・Tier 1 拡張診断・Tier 2 動的指標・整備記録を整列配置します。
    private func loadedContent(
        _ presentation: DrivetrainAnalysisPresentation,
        extendedPresentation: DrivetrainExtendedAnalysisPresentation,
        dynamicPresentation: AnalysisDynamicCategoryPresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: MacOSAnalysisMetrics.sectionSpacing) {
            MacOSDrivetrainAnalysisModeCard(
                section: presentation.transmissionModeSection,
                sessionCount: presentation.sessionCount,
                onEditProfile: { isProfileSheetPresented = true },
                onDismissFailure: { send(.preferencesErrorDismissed) }
            )

            if let stepped = presentation.steppedSection {
                MacOSDrivetrainAnalysisSteppedCard(section: stepped)
            }

            if let cvt = presentation.cvtSection {
                MacOSDrivetrainAnalysisCVTCard(section: cvt)
            }

            if presentation.throttleResponseSection.isVisible {
                MacOSDrivetrainAnalysisThrottleCard(section: presentation.throttleResponseSection)
            }

            if presentation.atfTemperatureSection.isVisible {
                MacOSDrivetrainAnalysisATFCard(section: presentation.atfTemperatureSection)
            }

            if extendedPresentation.torqueConverterSection.isVisible
                || !extendedPresentation.visibleDiscreteMetrics.isEmpty
                || extendedPresentation.linePressureSection.isVisible {
                MacOSDrivetrainAnalysisExtendedCard(presentation: extendedPresentation)
            }

            if dynamicPresentation.isVisible {
                MacOSAnalysisDynamicMetricsCard(
                    presentation: dynamicPresentation,
                    accessibilityIdentifier: "macos-drivetrain-dynamic-metrics-card"
                )
            }

            MacOSDrivetrainAnalysisMaintenanceCard(section: presentation.maintenanceSection)
        }
    }

    /// 読込中の案内カードです。
    private var loadingCard: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
            Text(LocalizedStringKey("analysis.drivetrain.loading"))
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
            Label(LocalizedStringKey("analysis.drivetrain.navigation.title"), systemImage: "gearshape.2")
        } description: {
            Text(LocalizedStringKey(state.failureKey ?? "analysis.drivetrain.empty_state"))
        } actions: {
            Button(LocalizedStringKey("analysis.drivetrain.action.refresh")) {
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
