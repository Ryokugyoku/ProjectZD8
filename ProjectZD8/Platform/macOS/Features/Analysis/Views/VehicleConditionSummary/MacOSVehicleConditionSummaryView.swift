#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向け「車両コンディション・性能総括 v2」のルートビューです。
///
/// `VehicleConditionSummaryState` と型付き `VehicleConditionSummaryAction` 送出のみを受け取り、
/// Model 具象型へ依存せず Feature 境界を維持したまま車両単位の 5 系統総括・比較・AI 要約を描画します。
struct MacOSVehicleConditionSummaryView: View {
    /// 表示対象の登録車両 ID です。
    let vehicleID: VehicleID
    /// 車両コンディション・性能総括の公開状態です。
    let state: VehicleConditionSummaryState
    /// 型付き操作を Application へ送出します。
    let send: (VehicleConditionSummaryAction) -> Void

    /// 読込状態に応じたメインワークスペースを描画します。
    ///
    /// 責務: 画面表示・車両切替時に `.vehicleSelected(vehicleID)` を送出し、状態ごとの表示を切り替えます。
    var body: some View {
        ScrollView {
            mainContent
                .padding(DesignSpacingTokens.xl)
                .frame(maxWidth: MacOSVehicleConditionSummaryMetrics.mainContentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle("analysis.condition.navigation.title")
        .toolbar {
            ToolbarItem(placement: .automatic) {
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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-vehicle-condition-summary")
    }

    /// ツールバー右側に配置する再読込ボタンです。
    private var refreshToolbarButton: some View {
        Button {
            send(.refreshRequested)
        } label: {
            Label("analysis.condition.action.refresh", systemImage: "arrow.clockwise")
        }
        .disabled(state.phase == .loading || state.isRefreshing)
        .accessibilityIdentifier("macos-vehicle-condition-refresh")
    }

    /// 読込段階に対応する画面本文を構築します。
    @ViewBuilder
    private var mainContent: some View {
        switch state.phase {
        case .idle, .loading:
            loadingView
        case .failed:
            failedView
        case .loaded:
            if let profile = state.profile {
                loadedContent(for: profile)
            } else {
                failedView
            }
        }
    }

    /// 初回データ読込中の表示です。
    private var loadingView: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
            Text("analysis.condition.loading")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: MacOSVehicleConditionSummaryMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityIdentifier("macos-vehicle-condition-loading")
    }

    /// 車両不在・保存先読込失敗時のエラー表示と再試行導線です。
    private var failedView: some View {
        ContentUnavailableView {
            Label("analysis.condition.navigation.title", systemImage: "exclamationmark.triangle")
        } description: {
            Text(LocalizedStringKey(state.failureKey ?? "analysis.condition.error.storage"))
        } actions: {
            Button("analysis.condition.action.retry") {
                send(.refreshRequested)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-vehicle-condition-retry")
        }
        .frame(maxWidth: .infinity, minHeight: MacOSVehicleConditionSummaryMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityIdentifier("macos-vehicle-condition-failed")
    }

    /// 読込完了後の総括カード群（ヘッダー・環境フィルタ・2 カラム比較＆グラフ・動的 5 系統）を構築します。
    ///
    /// 責務: `VehicleConditionSummaryPresentation` を構築し、各専用カードへ責務を委譲します。
    /// - Parameter profile: 統合済みの車両総括プロファイル。
    /// - Returns: 総括ダッシュボード全体 View。
    private func loadedContent(for profile: VehiclePerformanceProfile) -> some View {
        let presentation = VehicleConditionSummaryPresentation.build(from: profile)
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            MacOSVehicleConditionHeaderCard(
                vehicleProfile: state.vehicleProfile,
                header: presentation.header,
                isRefreshing: state.isRefreshing,
                onRefresh: { send(.refreshRequested) }
            )

            MacOSVehicleConditionEnvironmentFilterBar(
                summary: presentation.environmentSummary,
                onSelectFilter: { send(.environmentFilterChanged($0)) }
            )

            if profile.analyzedSessionCount == 0 {
                emptySessionsCard
                if !presentation.comparisonSummary.notes.isEmpty {
                    MacOSVehicleConditionTrendSummaryCard(
                        comparison: presentation.comparisonSummary,
                        narrativePhase: state.narrativePhase,
                        maintenanceItems: presentation.maintenanceItems,
                        hasAnalyzedSessions: false,
                        onRequestNarrative: { send(.narrativeRequested) }
                    )
                }
            } else {
                comparisonAndChartGrid(presentation: presentation)
                systemsSection(sections: presentation.systemSections)
            }
        }
    }

    /// 過去比較＆AI 総括カードと横断トレンドチャートを 2 カラム適応配置します。
    ///
    /// 責務: 十分なウィンドウ幅がある場合は 2 カラム、狭幅時は 1 カラムへ自然折返しします。
    private func comparisonAndChartGrid(presentation: VehicleConditionSummaryPresentation) -> some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: MacOSVehicleConditionSummaryMetrics.twoColumnMinItemWidth),
                    spacing: DesignSpacingTokens.lg,
                    alignment: .top
                )
            ],
            alignment: .leading,
            spacing: DesignSpacingTokens.lg
        ) {
            MacOSVehicleConditionTrendSummaryCard(
                comparison: presentation.comparisonSummary,
                narrativePhase: state.narrativePhase,
                maintenanceItems: presentation.maintenanceItems,
                hasAnalyzedSessions: true,
                onRequestNarrative: { send(.narrativeRequested) }
            )
            MacOSVehicleConditionTrendChartCard(chartData: presentation.trendChart)
        }
    }

    /// 動的 5 系統の折りたたみテーブル群を描画します。
    ///
    /// 責務: 5 系統見出しと各系統の `MacOSVehicleConditionSystemAccordionCard` を固定順で配置します。
    private func systemsSection(sections: [VehicleConditionSystemSection]) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Text("analysis.condition.systems.title")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            ForEach(sections) { section in
                MacOSVehicleConditionSystemAccordionCard(section: section)
            }
        }
    }

    /// 有効な解析対象セッションが 0 件の場合の透明な案内カードです。
    private var emptySessionsCard: some View {
        ContentUnavailableView(
            "analysis.condition.empty.title",
            systemImage: "gauge.with.dots.needle.0percent",
            description: Text("analysis.condition.empty.body")
        )
        .frame(maxWidth: .infinity, minHeight: MacOSVehicleConditionSummaryMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSVehicleConditionSummaryMetrics.cardCornerRadius))
        .accessibilityIdentifier("macos-vehicle-condition-empty")
    }
}
#endif
