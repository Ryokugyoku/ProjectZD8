#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 第 2 層「電装・ヘルス解析（#17）」のルートビューです。
struct MacOSElectricalAnalysisView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 型付き操作を Application へ送出します。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 電装・ヘルス解析ルートビューを初期化します。
    ///
    /// 責務: ワークスペース状態と Action 送出クロージャを保持します。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void
    ) {
        self.state = state
        self.send = send
    }

    /// 電装・ヘルス解析画面を描画します。
    ///
    /// 責務: スナップショット状態に応じて読込/空状態または電装解析カード群を整列表示します。
    var body: some View {
        ScrollView {
            mainContent
                .padding(.horizontal, MacOSAnalysisMetrics.horizontalPadding)
                .padding(.vertical, DesignSpacingTokens.lg)
                .frame(maxWidth: MacOSAnalysisMetrics.pageMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle(Text(LocalizedStringKey("analysis.electrical.navigation.title")))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-electrical-analysis-view")
    }

    /// 状態に応じた本文を切り替えます。
    @ViewBuilder
    private var mainContent: some View {
        if let snapshot = state.snapshot {
            loadedContent(
                ElectricalAnalysisPresentation.build(from: snapshot),
                extendedPresentation: ElectricalExtendedAnalysisPresentation.build(from: snapshot),
                dynamicPresentation: ElectricalExtendedAnalysisPresentation.buildDynamicMetricsPresentation(from: snapshot)
            )
        } else if state.phase == .loading {
            loadingCard
        } else {
            emptyStateCard
        }
    }

    /// 読込完了時の電装・ヘルス解析カード群を構築します。
    ///
    /// 責務: Capability 駆動で各電装カード・Tier 1 拡張カード・Tier 2 動的指標カードを表示し、非対応車両時は透明案内と整備履歴を表示します。
    private func loadedContent(
        _ presentation: ElectricalAnalysisPresentation,
        extendedPresentation: ElectricalExtendedAnalysisPresentation,
        dynamicPresentation: AnalysisDynamicCategoryPresentation
    ) -> some View {
        VStack(alignment: .leading, spacing: MacOSAnalysisMetrics.sectionSpacing) {
            if !presentation.hasAnyVisibleTelemetrySection && !extendedPresentation.isVisible && !dynamicPresentation.isVisible {
                unsupportedTelemetryBanner
            }

            if presentation.voltageTrendSection.isVisible {
                MacOSElectricalAnalysisVoltageTrendCard(section: presentation.voltageTrendSection)
            }

            if presentation.sourceIsolationSection.isVisible {
                MacOSElectricalAnalysisSourceIsolationCard(section: presentation.sourceIsolationSection)
            }

            if presentation.chargingBalanceSection.isVisible {
                MacOSElectricalAnalysisChargingBalanceCard(section: presentation.chargingBalanceSection)
            }

            if presentation.diagnosticDistanceSection.isVisible {
                MacOSElectricalAnalysisDiagnosticCard(section: presentation.diagnosticDistanceSection)
            }

            if extendedPresentation.isVisible {
                MacOSElectricalAnalysisExtendedCard(presentation: extendedPresentation)
            }

            if dynamicPresentation.isVisible {
                MacOSAnalysisDynamicMetricsCard(
                    presentation: dynamicPresentation,
                    accessibilityIdentifier: "macos-electrical-dynamic-metrics-card"
                )
            }

            MacOSElectricalAnalysisMaintenanceCard(section: presentation.maintenanceSection)
        }
    }

    /// 電圧・MIL 系 PID が非対応かつ未実測の場合の案内カードです。
    private var unsupportedTelemetryBanner: some View {
        DesignStatusNoticeRow(
            systemImage: "bolt.slash",
            iconColor: DesignColorTokens.textSecondary,
            titleKey: "analysis.electrical.unsupported.title",
            messageKey: "analysis.electrical.unsupported.message"
        )
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// 読込中の案内カードです。
    private var loadingCard: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
            Text(LocalizedStringKey("analysis.electrical.loading"))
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
            Label(LocalizedStringKey("analysis.electrical.navigation.title"), systemImage: "bolt.car")
        } description: {
            Text(LocalizedStringKey(state.failureKey ?? "analysis.electrical.empty_state"))
        } actions: {
            Button(LocalizedStringKey("analysis.electrical.action.refresh")) {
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
