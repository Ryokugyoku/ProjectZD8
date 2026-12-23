#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向け第 1 層「全体解析ハブ（#12）」のルート画面です。
struct MacOSAnalysisHubView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// 解析ワークスペース操作を送信するクロージャです。
    let send: (AnalysisWorkspaceAction) -> Void
    /// AppShell 側の選択車両 ID を同期更新するクロージャです。
    let onSelectVehicle: ((VehicleID?) -> Void)?

    /// 全体解析ハブ画面を初期化します。
    ///
    /// 責務: `AnalysisWorkspaceState`・操作送出クロージャ・車両選択同期クロージャを保持します。
    /// - Parameters:
    ///   - state: 解析ワークスペース状態。
    ///   - send: 操作送出クロージャ。
    ///   - onSelectVehicle: 車両切替時に AppShell へ通知するクロージャ。
    init(
        state: AnalysisWorkspaceState,
        send: @escaping (AnalysisWorkspaceAction) -> Void,
        onSelectVehicle: ((VehicleID?) -> Void)? = nil
    ) {
        self.state = state
        self.send = send
        self.onSelectVehicle = onSelectVehicle
    }

    /// 状態から構築したハブ用純粋プレゼンテーションです。
    private var presentation: AnalysisHubPresentation {
        AnalysisHubPresentation.build(from: state)
    }

    /// `NavigationStack` 付きのハブコンテンツ・一括 DL 確認アラート・5 系統遷移先を描画します。
    ///
    /// 責務: 全体観察安定指標・一括 DL・5 系統 Bento グリッド・整備ケア・各種空/エラー状態を統括します。
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: MacOSAnalysisMetrics.sectionSpacing) {
                    workspaceContent
                }
                .padding(MacOSAnalysisMetrics.horizontalPadding)
                .frame(maxWidth: MacOSAnalysisMetrics.pageMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .background(DesignColorTokens.backgroundGrouped)
            .navigationTitle(Text(LocalizedStringKey("analysis.hub.title")))
            .toolbar {
                ToolbarItem(placement: .automatic) {
                    refreshToolbarButton
                }
            }
            .navigationDestination(for: MacOSAnalysisRoute.self) { route in
                destinationView(for: route)
            }
        }
        .alert(
            Text(LocalizedStringKey(confirmationAlertTitleKey)),
            isPresented: batchConfirmationBinding,
            presenting: presentation.batchDownloadBanner.confirmationAlert
        ) { alert in
            Button(LocalizedStringKey(alert.confirmButtonKey)) {
                send(.batchDownloadConfirmed)
            }
            Button(LocalizedStringKey(alert.cancelButtonKey), role: .cancel) {
                send(.batchDownloadConfirmationDismissed)
            }
        } message: { alert in
            Text(LocalizedStringKey(alert.messageKey))
                + Text(verbatim: "\n\(alert.targetSessionCount) · \(alert.formattedEstimatedSize)")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub")
    }

    /// 状態に応じたワークスペース本文を切り替えます。
    @ViewBuilder
    private var workspaceContent: some View {
        let model = presentation
        if let failureKey = model.failureKey, !model.hasSnapshot {
            failedStateView(failureKey: failureKey)
        } else if model.isLoading && !model.hasSnapshot {
            loadingStateView
        } else if model.selectedVehicleID == nil || model.phase == .idle {
            emptyStateCard(key: model.emptyStateKey ?? "analysis.hub.empty.no_vehicle", showsVehicleMenu: !model.vehicleOptions.isEmpty)
        } else {
            loadedWorkspaceSections(model: model)
        }
    }

    /// 車両選択済み状態（読込済み・再読込中・フィルタ 0 件を含む）のセクション群です。
    ///
    /// 責務: ヘッダー・フィルタ・一括 DL バナーを保ちつつ、データ有無に応じた本文を配置します。
    @ViewBuilder
    private func loadedWorkspaceSections(model: AnalysisHubPresentation) -> some View {
        if let failureKey = model.failureKey {
            localErrorBanner(key: failureKey)
        }
        MacOSAnalysisHubHeaderCard(
            presentation: model,
            onSelectVehicle: { selectVehicle($0) },
            onChangePeriod: { send(.periodFilterChanged($0)) },
            onChangeWeather: { send(.weatherFilterChanged($0)) },
            onToggleWeatherCorrection: { send(.weatherCorrectionToggled($0)) },
            onRefresh: { send(.refreshRequested) }
        )
        if model.batchDownloadBanner.mode != .hidden || model.batchDownloadBanner.failureKey != nil {
            MacOSAnalysisHubBatchDownloadBanner(
                banner: model.batchDownloadBanner,
                onRequestDownload: { send(.batchDownloadRequested) },
                onCancelDownload: { send(.batchDownloadCancelled) },
                onDismissError: { send(.batchDownloadErrorDismissed) }
            )
        }
        if let emptyKey = model.emptyStateKey {
            emptyStateCard(key: emptyKey, showsVehicleMenu: false)
        } else {
            MacOSAnalysisHubStabilityCard(summary: model.overallStability)
            MacOSAnalysisHubSystemGrid(cards: model.systemCards)
            MacOSAnalysisHubCareSection(careSummary: model.maintenanceCare)
        }
    }

    /// 第 2 層 5 系統詳細画面への Push 遷移先を返します。
    ///
    /// 責務: `MacOSAnalysisRoute` に対応する各系統詳細ルートビューを生成します。
    @ViewBuilder
    private func destinationView(for route: MacOSAnalysisRoute) -> some View {
        switch route {
        case .engine:
            MacOSEngineAnalysisView(state: state, send: send)
        case .thermalManagement:
            MacOSThermalAnalysisView(state: state, send: send)
        case .drivetrain:
            MacOSDrivetrainAnalysisView(state: state, send: send)
        case .drivingBehavior:
            MacOSDrivingAnalysisView(state: state, send: send)
        case .electrical:
            MacOSElectricalAnalysisView(state: state, send: send)
        }
    }

    /// ツールバーの再読込ボタンです。
    private var refreshToolbarButton: some View {
        Button {
            send(.refreshRequested)
        } label: {
            Label(LocalizedStringKey("analysis.hub.action.refresh"), systemImage: "arrow.clockwise")
        }
        .disabled(presentation.isLoading || presentation.isRefreshing || presentation.selectedVehicleID == nil)
    }

    /// 初回解析読込中のプレースホルダー表示です。
    private var loadingStateView: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
            Text(LocalizedStringKey("analysis.loading"))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: MacOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("macos-analysis-hub-loading")
    }

    /// スナップショット不在時のローカルエラー表示カードです。
    private func failedStateView(failureKey: String) -> some View {
        ContentUnavailableView {
            Label(LocalizedStringKey("analysis.hub.title"), systemImage: "exclamationmark.triangle")
        } description: {
            Text(LocalizedStringKey(failureKey))
        } actions: {
            Button(LocalizedStringKey("analysis.hub.batch_download.action.retry")) {
                send(.refreshRequested)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
        }
        .frame(maxWidth: .infinity, minHeight: MacOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
    }

    /// データあり状態での再集計失敗時に表示する非侵入型のローカルエラーバナーです。
    private func localErrorBanner(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Spacer(minLength: 0)
            Button(LocalizedStringKey("analysis.hub.batch_download.action.retry")) {
                send(.refreshRequested)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.destructiveRed.opacity(0.10),
            in: DesignRadiusTokens.shape(MacOSAnalysisMetrics.groupedCornerRadius)
        )
    }

    /// 車両未選択・セッションなし・フィルタ一致なしの空状態カードです。
    private func emptyStateCard(key: String, showsVehicleMenu: Bool) -> some View {
        ContentUnavailableView {
            Label(LocalizedStringKey("analysis.hub.title"), systemImage: "chart.xyaxis.line")
        } description: {
            Text(LocalizedStringKey(key))
        } actions: {
            if showsVehicleMenu {
                Menu(LocalizedStringKey("analysis.hub.action.switch_vehicle")) {
                    ForEach(presentation.vehicleOptions) { option in
                        Button(option.name) {
                            selectVehicle(option.id)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: MacOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("macos-analysis-hub-empty")
    }

    /// 一括ダウンロード確認アラート用の見出しキーです。
    private var confirmationAlertTitleKey: String {
        presentation.batchDownloadBanner.confirmationAlert?.titleKey ?? "analysis.hub.batch_download.confirm.title"
    }

    /// 一括ダウンロード確認アラート表示状態のバインディングです。
    private var batchConfirmationBinding: Binding<Bool> {
        Binding(
            get: { presentation.batchDownloadBanner.confirmationAlert != nil },
            set: { isPresented in
                if !isPresented {
                    send(.batchDownloadConfirmationDismissed)
                }
            }
        )
    }

    /// ハブ画面での車両切替を AppShell または解析ワークスペースへ伝播します。
    ///
    /// 責務: `onSelectVehicle` 指定時は AppShell 経由の単一同期を行い、未指定時はワークスペースへ直接送出します。
    private func selectVehicle(_ vehicleID: VehicleID?) {
        if let onSelectVehicle {
            onSelectVehicle(vehicleID)
        } else {
            send(.vehicleSelected(vehicleID))
        }
    }
}
#endif
