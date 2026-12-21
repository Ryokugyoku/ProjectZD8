#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 向けの独立画面「車両コンディション・性能総括 v2」のルートビューです。
struct IOSVehicleConditionSummaryView: View {
    /// 表示対象の登録車両 ID です。
    let vehicleID: VehicleID
    /// 車両コンディション総括の公開状態です。
    let state: VehicleConditionSummaryState
    /// 車両総括の型付き操作を Application へ通知します。
    let send: (VehicleConditionSummaryAction) -> Void

    /// 車両表示開始・更新・終了時のライフサイクルを接続し、状態に応じた画面内容を描画します。
    ///
    /// 責務: `.task(id: vehicleID)` で総括読込を開始し、loading / loaded / failed と環境フィルタ・5 系統カードを統括します。
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.sectionSpacing) {
                if state.isRefreshing {
                    refreshBanner
                }
                mainContent
            }
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.vertical, DesignSpacingTokens.md)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("analysis.condition.navigation.title")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                refreshToolbarButton
            }
        }
        .task(id: vehicleID) {
            send(.vehicleSelected(vehicleID))
        }
        .onDisappear {
            if state.selectedVehicleID == vehicleID {
                send(.dismissed)
            }
        }
        .accessibilityIdentifier("ios-vehicle-condition-summary")
    }

    /// 公開状態に応じた本文コンテンツです。
    @ViewBuilder
    private var mainContent: some View {
        switch state.phase {
        case .idle, .loading:
            loadingView
        case .failed:
            failedView
        case .loaded:
            if let profile = state.profile {
                loadedContent(profile: profile)
            } else {
                failedView
            }
        }
    }

    /// 構築済み `VehiclePerformanceProfile` の詳細表示です。
    ///
    /// 責務: ヘッダー・環境フィルタを常時表示し、有効セッション数に応じて総括カード群または空状態カードを配置します。
    private func loadedContent(profile: VehiclePerformanceProfile) -> some View {
        let presentation = VehicleConditionSummaryPresentation.build(from: profile)
        return VStack(alignment: .leading, spacing: IOSVehicleConditionSummaryMetrics.sectionSpacing) {
            IOSVehicleConditionHeaderCard(
                vehicleProfile: state.vehicleProfile,
                header: presentation.header
            )
            IOSVehicleConditionEnvironmentFilterBar(
                environmentSummary: presentation.environmentSummary,
                onSelectFilter: { send(.environmentFilterChanged($0)) }
            )
            if presentation.header.analyzedSessionCount == 0 {
                emptyAnalyzedView
            } else {
                IOSVehicleConditionTrendSummaryCard(
                    comparison: presentation.comparisonSummary,
                    narrativePhase: state.narrativePhase,
                    maintenanceItems: presentation.maintenanceItems,
                    onRequestNarrative: { send(.narrativeRequested) }
                )
                IOSVehicleConditionTrendChartCard(chartData: presentation.trendChart)
                Text("analysis.condition.systems.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                ForEach(presentation.systemSections) { section in
                    IOSVehicleConditionSystemAccordionCard(section: section)
                }
            }
        }
    }

    /// 再読込実行中の控えめな進捗バナーです。
    private var refreshBanner: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
            Text("analysis.condition.header.refreshing")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard)
    }

    /// 初回読込中のスピナー表示です。
    private var loadingView: some View {
        ProgressView("analysis.condition.loading")
            .tint(DesignColorTokens.accentCyan)
            .frame(maxWidth: .infinity, minHeight: IOSVehicleConditionSummaryMetrics.statusMinHeight)
            .padding(DesignSpacingTokens.xl)
            .designSurface(.contentCard)
    }

    /// 読込失敗または車両不在時のエラー表示と再試行ボタンです。
    private var failedView: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: IOSVehicleConditionSummaryMetrics.statusIconSize))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(state.failureKey ?? "analysis.condition.error.storage"))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.center)
            Button {
                send(.vehicleSelected(vehicleID))
            } label: {
                Label("analysis.condition.action.retry", systemImage: "arrow.clockwise")
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-vehicle-condition-retry")
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity, minHeight: IOSVehicleConditionSummaryMetrics.statusMinHeight)
        .designSurface(.contentCard)
    }

    /// 集計対象セッションが 0 件の場合の空状態カードです。
    private var emptyAnalyzedView: some View {
        ContentUnavailableView(
            "analysis.condition.empty.title",
            systemImage: "waveform.path.ecg",
            description: Text("analysis.condition.empty.body")
        )
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, minHeight: IOSVehicleConditionSummaryMetrics.statusMinHeight)
        .designSurface(.contentCard)
    }

    /// ツールバー右上の手動更新ボタンです。
    private var refreshToolbarButton: some View {
        Button {
            send(.refreshRequested)
        } label: {
            Label("analysis.condition.action.refresh", systemImage: "arrow.clockwise")
        }
        .tint(DesignColorTokens.accentCyan)
        .disabled(state.phase == .loading || state.isRefreshing)
        .accessibilityIdentifier("ios-vehicle-condition-refresh")
    }
}
#endif
