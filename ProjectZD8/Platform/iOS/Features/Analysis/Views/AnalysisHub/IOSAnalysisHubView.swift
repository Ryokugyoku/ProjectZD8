#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の第 1 層「全体解析ハブ（#12）」画面です。
struct IOSAnalysisHubView: View {
    /// 解析ワークスペースの現在状態です。
    let state: AnalysisWorkspaceState
    /// AppShell と共有する選択中車両 ID バインディングです。
    @Binding var selectedVehicleID: VehicleID?
    /// 登録済み車両一覧です。
    let vehicles: [VehicleProfile]
    /// 解析ワークスペースへ型付き操作を通知するクロージャです。
    let send: (AnalysisWorkspaceAction) -> Void
    /// 設定シートを開くクロージャです。
    let openSettings: () -> Void

    /// 現在表示中の算出根拠 `ⓘ` シート項目です。
    @State private var activeInspectorItem: DesignCalculationInspectorItem?

    /// 全体解析ハブ画面を生成します。
    ///
    /// 責務: ワークスペース状態・車両選択バインディング・車両一覧・操作クロージャ・設定導線を保持します。
    init(
        state: AnalysisWorkspaceState,
        selectedVehicleID: Binding<VehicleID?>,
        vehicles: [VehicleProfile],
        send: @escaping (AnalysisWorkspaceAction) -> Void,
        openSettings: @escaping () -> Void
    ) {
        self.state = state
        self._selectedVehicleID = selectedVehicleID
        self.vehicles = vehicles
        self.send = send
        self.openSettings = openSettings
    }

    /// 全体解析ハブのスクロール本文・5 系統 Push 遷移・確認アラート・`ⓘ` シートを構成します。
    ///
    /// 責務: 既存 `NavigationStack` 内で 5 系統詳細画面への Push 遷移とワークスペース全体操作を統括します。
    var body: some View {
        let presentation = AnalysisHubPresentation.build(from: state)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: IOSAnalysisMetrics.sectionSpacing) {
                hubContent(presentation: presentation)
            }
            .padding(.horizontal, IOSAnalysisMetrics.horizontalPadding)
            .padding(.top, DesignSpacingTokens.sm)
            .padding(.bottom, DesignSpacingTokens.xl)
        }
        .refreshable {
            send(.refreshRequested)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("analysis.hub.title")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                settingsToolbarButton
            }
        }
        .navigationDestination(for: IOSAnalysisRoute.self) { route in
            destinationView(for: route)
        }
        .sheet(item: $activeInspectorItem) { item in
            DesignCalculationInspectorSheet(item: item)
        }
        .alert(
            Text(LocalizedStringKey(confirmationTitleKey(from: presentation))),
            isPresented: confirmationAlertBinding(from: presentation),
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
        .accessibilityIdentifier("ios-analysis-hub")
    }

    /// 読込段階とスナップショット有無に応じたハブ本文を構築します。
    ///
    /// 責務: ローディング・ローカルエラー・一括 DL バナー・観察安定指標・5 系統 Bento・ケア目安を配置します。
    @ViewBuilder
    private func hubContent(presentation: AnalysisHubPresentation) -> some View {
        IOSAnalysisHubHeaderCard(
            presentation: presentation,
            selectedVehicleID: $selectedVehicleID,
            vehicles: vehicles,
            send: send
        )

        if let failureKey = presentation.failureKey {
            localFailureBanner(key: failureKey)
        }

        if presentation.batchDownloadBanner.mode != .hidden || presentation.batchDownloadBanner.failureKey != nil {
            IOSAnalysisHubBatchDownloadBanner(banner: presentation.batchDownloadBanner, send: send)
        }

        if presentation.isLoading && !presentation.hasSnapshot {
            loadingCard
        } else if let emptyKey = presentation.emptyStateKey, !presentation.hasSnapshot {
            emptyStateCard(key: emptyKey)
        } else {
            IOSAnalysisHubFilterCard(filterState: presentation.filterState, send: send)
            if let emptyKey = presentation.emptyStateKey {
                emptyStateCard(key: emptyKey)
            } else {
                IOSAnalysisHubStabilityCard(
                    summary: presentation.overallStability,
                    onInspect: { inspector in
                        activeInspectorItem = IOSAnalysisInspectorAdapter.makeItem(
                            from: inspector,
                            id: "hub.overall_stability"
                        )
                    }
                )
                IOSAnalysisHubBentoGrid(cards: presentation.systemCards)
                IOSAnalysisHubMaintenanceCareCard(summary: presentation.maintenanceCare)
            }
        }
    }

    /// 第 2 層 5 系統詳細画面への Push 遷移先ビューを返します。
    ///
    /// 責務: `IOSAnalysisRoute` に応じた 5 系統 iOS 詳細画面を構築します。
    @ViewBuilder
    private func destinationView(for route: IOSAnalysisRoute) -> some View {
        switch route {
        case .engine:
            IOSEngineAnalysisView(state: state, send: send)
        case .thermalManagement:
            IOSThermalAnalysisView(state: state, send: send)
        case .drivetrain:
            IOSDrivetrainAnalysisView(state: state, send: send)
        case .drivingBehavior:
            IOSDrivingAnalysisView(state: state, send: send)
        case .electrical:
            IOSElectricalAnalysisView(state: state, send: send)
        }
    }

    /// 右上ツールバーの設定シート起動ボタンです。
    private var settingsToolbarButton: some View {
        Button(action: openSettings) {
            Image(systemName: "gearshape")
                .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                .contentShape(Rectangle())
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityLabel(Text("ios.navigation.settings"))
        .accessibilityIdentifier("ios-analysis-settings-button")
    }

    /// 初回データ読込中のカードです。
    private var loadingCard: some View {
        VStack(spacing: DesignSpacingTokens.md) {
            ProgressView()
                .tint(DesignColorTokens.accentCyan)
            Text("analysis.loading")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .frame(maxWidth: .infinity, minHeight: IOSAnalysisMetrics.statusMinHeight)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 解析画面内に閉じたローカルエラーバナーです（他タブを乗っ取りません）。
    ///
    /// 責務: 取得失敗メッセージと再試行導線をハブ内ローカルカードとして表示します。
    private func localFailureBanner(key: String) -> some View {
        HStack(alignment: .center, spacing: IOSAnalysisMetrics.cardSpacing) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("analysis.retry") {
                send(.refreshRequested)
            }
            .font(DesignTypographyTokens.footnote.weight(.semibold))
            .tint(DesignColorTokens.accentCyan)
        }
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-analysis-hub-error-banner")
    }

    /// 車両未選択・セッション 0 件・フィルタ一致 0 件時の案内カードです。
    ///
    /// 責務: 空状態の理由を客観表現で提示します。
    private func emptyStateCard(key: String) -> some View {
        ContentUnavailableView(
            LocalizedStringKey(key),
            systemImage: "waveform.path.ecg"
        )
        .padding(IOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, minHeight: IOSAnalysisMetrics.statusMinHeight)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 確認アラート表示用の `Binding<Bool>` を生成します。
    ///
    /// 責務: 状態側の `confirmationAlert` 有無と SwiftUI アラートの閉じる操作を同期します。
    private func confirmationAlertBinding(from presentation: AnalysisHubPresentation) -> Binding<Bool> {
        Binding(
            get: { presentation.batchDownloadBanner.confirmationAlert != nil },
            set: { isPresented in
                if !isPresented && presentation.batchDownloadBanner.confirmationAlert != nil {
                    send(.batchDownloadConfirmationDismissed)
                }
            }
        )
    }

    /// 確認アラートのタイトルキーを返します。
    ///
    /// 責務: アラート非表示時でも型安全なフォールバックキーを返します。
    private func confirmationTitleKey(from presentation: AnalysisHubPresentation) -> String {
        presentation.batchDownloadBanner.confirmationAlert?.titleKey ?? "analysis.hub.batch_download.confirm.title"
    }
}
#endif
