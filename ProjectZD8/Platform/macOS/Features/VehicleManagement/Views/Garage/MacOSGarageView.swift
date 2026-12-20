#if os(macOS)
import SwiftUI

/// macOS で登録車両の 2 ペイン一覧詳細、OBD 識別確認、編集導線を描画します。
struct MacOSGarageView: View {
    /// 検索フィールドの入力文字列です。
    @State private var searchQuery = ""
    /// 右詳細ペインで選択表示している車両 ID です。
    @State private var selectedVehicleID: VehicleID? = nil
    /// 削除確認中の車両です。
    @State private var deletionCandidate: VehicleProfile? = nil
    /// Garage 内の階層ナビゲーション経路です。
    @State private var navigationState = MacOSGarageNavigationState()
    /// Application が公開する車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 車両コンディション・性能総括の公開状態です。
    let vehicleConditionSummaryState: VehicleConditionSummaryState
    /// 車両コンディション・性能総括の操作通知先です。
    let sendVehicleConditionSummary: (VehicleConditionSummaryAction) -> Void

    /// 車両管理状態に応じて識別確認・編集・2 ペイン一覧詳細を切り替えます。
    ///
    /// 責務: 2 ペイン選択状態同期、階層ナビゲーション、統合ツールバーアクション、PID 設定シート、削除確認を統括します。
    var body: some View {
        let filtered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: searchQuery)
        let selected = MacOSGarageSelectionState.resolvedSelectedVehicle(in: filtered, selectedID: selectedVehicleID)

        NavigationStack(path: $navigationState.path) {
            Group {
                if state.phase == .confirmingIdentification, let snapshot = state.pendingIdentification {
                    MacOSGarageIdentificationConfirmationView(snapshot: snapshot, send: send)
                } else if let vehicle = state.editingVehicle,
                          state.phase == .registering || state.phase == .editing {
                    editorView(for: vehicle)
                } else {
                    twoPaneCatalog(filtered: filtered, selected: selected)
                }
            }
            .navigationTitle("garage.title")
            .toolbar {
                garageToolbar(selected: selected)
            }
            .navigationDestination(for: MacOSGarageRoute.self, destination: garageDestination)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-garage-screen")
        }
        .onAppear {
            selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
                in: filtered,
                selectedID: selectedVehicleID
            )
            reconcileNavigation(vehicles: state.vehicles, phase: state.phase)
            send(.refreshRequested)
        }
        .onChange(of: state.vehicles) { _, vehicles in
            let nextFiltered = MacOSGarageSelectionState.filteredVehicles(in: vehicles, query: searchQuery)
            selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
                in: nextFiltered,
                selectedID: selectedVehicleID
            )
            reconcileNavigation(vehicles: vehicles, phase: state.phase)
        }
        .onChange(of: state.phase) { _, phase in
            reconcileNavigation(vehicles: state.vehicles, phase: phase)
        }
        .onChange(of: searchQuery) { _, _ in
            let nextFiltered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: searchQuery)
            selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
                in: nextFiltered,
                selectedID: selectedVehicleID
            )
        }
        .sheet(isPresented: pidSettingsBinding) {
            MacOSVehiclePIDSettingsView(items: state.pidSelectionItems, send: send)
        }
        .alert(
            "garage.delete.title",
            isPresented: deletionAlertBinding,
            presenting: deletionCandidate
        ) { vehicle in
            Button("garage.delete.action", role: .destructive) {
                deletionCandidate = nil
                send(.vehicleDeleted(vehicle.id))
            }
            Button("garage.cancel", role: .cancel) {
                deletionCandidate = nil
            }
        } message: { _ in
            Text("garage.delete.message")
        }
    }

    /// 左リスト・1pt 区切り線・右詳細ペインの 2 ペインカタログを構築します。
    ///
    /// 責務: AppShell 側の `NavigationSplitView` と干渉しない `HStack` 構成の 2 ペインを描画します。
    /// - Parameters:
    ///   - filtered: 検索適用後の車両一覧。
    ///   - selected: 現在選択中の車両プロフィール。
    /// - Returns: 2 ペインビュー。
    private func twoPaneCatalog(
        filtered: [VehicleProfile],
        selected: VehicleProfile?
    ) -> some View {
        let summaryMetrics = GaragePresentationContent.summaryMetrics(
            vehicles: state.vehicles,
            activityByVehicleID: state.activityByVehicleID
        )
        return HStack(spacing: 0) {
            MacOSGarageSidebarList(
                vehicles: filtered,
                totalVehicleCount: state.vehicles.count,
                summaryMetrics: summaryMetrics,
                activityByVehicleID: state.activityByVehicleID,
                selectedVehicleID: selected?.id,
                searchQuery: $searchQuery,
                onSelect: { selectedVehicleID = $0 }
            )
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(width: 1)
            MacOSGarageDetailPane(
                state: state,
                selectedVehicle: selected,
                send: send,
                onDelete: { deletionCandidate = $0 },
                onOpenConditionSummary: { navigationState.openVehicleCondition(for: $0) }
            )
        }
    }

    /// 一覧表示時に統合ツールバーへ配置する操作ボタン群です。
    ///
    /// 責務: `MacOSGarageToolbarState` に基づき、選択車両操作群と一覧全体操作群をツールバーへ配置します。
    /// - Parameter selected: 現在選択中の車両プロフィール。
    /// - Returns: ツールバー項目群。
    @ToolbarContentBuilder
    private func garageToolbar(selected: VehicleProfile?) -> some ToolbarContent {
        let toolbarState = MacOSGarageToolbarState(state: state, selectedVehicle: selected)
        if toolbarState.isVisible {
            if !toolbarState.selectionItems.isEmpty {
                ToolbarItemGroup(placement: .primaryAction) {
                    ForEach(toolbarState.selectionItems) { item in
                        toolbarButton(for: item)
                    }
                }
                ToolbarSpacer(.fixed, placement: .primaryAction)
            }
            ToolbarItemGroup(placement: .primaryAction) {
                ForEach(toolbarState.catalogItems) { item in
                    toolbarButton(for: item)
                }
            }
        }
    }

    /// 1 件のツールバー項目仕様をスタイル・ツールチップ付きのボタンへ変換します。
    ///
    /// 責務: アイコン＋タイトル表示、ツールチップ、無効状態、アクセシビリティ識別子を統一的に適用します。
    /// - Parameter item: 描画対象のツールバー項目仕様。
    /// - Returns: 設定済みのツールバーボタンビュー。
    @ViewBuilder
    private func toolbarButton(for item: MacOSGarageToolbarState.ToolbarItemContent) -> some View {
        let baseButton = Button {
            send(item.action.managementAction)
        } label: {
            Label(LocalizedStringKey(item.titleKey), systemImage: item.symbolName)
        }
        .labelStyle(.titleAndIcon)
        .help(LocalizedStringKey(item.helpKey))
        .disabled(!item.isEnabled)
        .accessibilityIdentifier(item.accessibilityIdentifier)

        if item.isProminent {
            baseButton
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
        } else {
            baseButton
        }
    }

    /// 編集画面を現在状態の関連属性と接続して生成します。
    ///
    /// 責務: ドラフト保護用セッション ID・写真世代・保存中状態・エラーキー・手動追加フラグをエディタへ引き渡します。
    /// - Parameter vehicle: 編集対象の車両プロフィール。
    /// - Returns: macOS 編集画面ビュー。
    private func editorView(for vehicle: VehicleProfile) -> some View {
        MacOSVehicleEditorView(
            vehicle: vehicle,
            editingSessionID: state.editingSessionID,
            photoRevision: state.photoRevision,
            isSaving: state.isSaving,
            isRegistration: state.phase == .registering,
            registrationOrigin: state.registrationOrigin,
            editorFailureKey: state.editorFailureKey,
            send: send
        )
    }

    /// PID 設定シートの表示バインディングです。
    private var pidSettingsBinding: Binding<Bool> {
        Binding(
            get: { state.pidSettingsVehicleID != nil },
            set: { if !$0 { send(.pidSettingsClosed) } }
        )
    }

    /// 削除確認アラートの表示バインディングです。
    private var deletionAlertBinding: Binding<Bool> {
        Binding(
            get: { deletionCandidate != nil },
            set: { if !$0 { deletionCandidate = nil } }
        )
    }

    /// Garage 内の遷移先画面を解決します。
    ///
    /// 責務: `MacOSGarageRoute` を対応する macOS 遷移先ビューへ変換します。
    /// - Parameter route: 表示する遷移ルート。
    /// - Returns: 遷移先の画面ビュー。
    @ViewBuilder
    private func garageDestination(_ route: MacOSGarageRoute) -> some View {
        switch route {
        case let .vehicleCondition(vehicleID):
            MacOSVehicleConditionSummaryView(
                vehicleID: vehicleID,
                state: vehicleConditionSummaryState,
                send: sendVehicleConditionSummary
            )
        }
    }

    /// 車両削除や画面段階切替に応じて Garage ナビゲーション経路を整合させます。
    ///
    /// 責務: 対象車両が消滅した場合や編集移行時に総括画面を安全にポップし、必要に応じて `.dismissed` を送出します。
    /// - Parameters:
    ///   - vehicles: 最新の登録車両配列。
    ///   - phase: 現在の車両管理段階。
    private func reconcileNavigation(vehicles: [VehicleProfile], phase: VehicleManagementState.Phase) {
        let dismissesAllRoutes = phase == .confirmingIdentification || phase == .registering || phase == .editing
        guard let dismissedVehicleID = navigationState.reconcile(
            availableVehicleIDs: Set(vehicles.map(\.id)),
            dismissesAllRoutes: dismissesAllRoutes
        ) else {
            return
        }
        if vehicleConditionSummaryState.selectedVehicleID == dismissedVehicleID {
            sendVehicleConditionSummary(.dismissed)
        }
    }
}
#endif
