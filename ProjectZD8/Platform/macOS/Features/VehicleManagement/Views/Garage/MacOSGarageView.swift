#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で登録車両の 2 ペイン一覧詳細、OBD 識別確認、編集導線を描画します。
struct MacOSGarageView: View {
    /// 親 View から引き継ぐ現在のロケールです。
    @Environment(\.locale) private var locale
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
    /// 指定車両の全体解析ハブを開くコールバックです。
    let onOpenAnalysisHub: (VehicleID) -> Void
    /// AppShell サイドバーから引き継ぐ外部選択車両 ID です。
    let externalSelectedVehicleID: VehicleID?
    /// Garage 内でユーザーが明示的に車両を選択したときに AppShell へ通知するクロージャです。
    let onSelectVehicle: (VehicleID?) -> Void
    /// 実験的／検証 PID を PID 設定一覧へ表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 現在接続または走行記録が進行中かどうかです。
    let isConnectionActive: Bool
    /// 実験的／検証 PID 表示設定の変更を通知するクロージャです。
    let changeShowsExperimentalPIDs: (Bool) -> Void
    /// 独自 PID 探索・数式ラボ・コミュニティ共有のモデルです。未配線時は `nil`。
    let pidExplorer: PIDExplorerModel?
    /// セッション Hex ラボで選択できる記録済みセッション一覧です。
    let availableSessionsForPIDExplorer: [ConnectionSession]
    /// PID 設定シートを閉じた直後に独自 PID 探索シートを開く保留フラグです。
    @State private var pendingPIDExplorerOpen = false
    /// 独自 PID 探索・数式ラボシートの表示状態です。
    @State private var isPIDExplorerPresented = false

    /// 車両管理状態と外部車両選択同期・PID 設定連携を受け取って macOS Garage 画面を生成します。
    ///
    /// 責務: 必須依存、全体解析ハブ遷移、AppShell との双方向選択同期および PID 設定・独自 PID 探索用補助引数を初期化します。
    init(
        state: VehicleManagementState,
        send: @escaping (VehicleManagementAction) -> Void,
        onOpenAnalysisHub: @escaping (VehicleID) -> Void,
        externalSelectedVehicleID: VehicleID? = nil,
        onSelectVehicle: @escaping (VehicleID?) -> Void = { _ in },
        showsExperimentalPIDs: Bool = false,
        isConnectionActive: Bool = false,
        changeShowsExperimentalPIDs: @escaping (Bool) -> Void = { _ in },
        pidExplorer: PIDExplorerModel? = nil,
        availableSessionsForPIDExplorer: [ConnectionSession] = []
    ) {
        self.state = state
        self.send = send
        self.onOpenAnalysisHub = onOpenAnalysisHub
        self.externalSelectedVehicleID = externalSelectedVehicleID
        self.onSelectVehicle = onSelectVehicle
        self.showsExperimentalPIDs = showsExperimentalPIDs
        self.isConnectionActive = isConnectionActive
        self.changeShowsExperimentalPIDs = changeShowsExperimentalPIDs
        self.pidExplorer = pidExplorer
        self.availableSessionsForPIDExplorer = availableSessionsForPIDExplorer
    }

    /// 車両管理状態に応じて識別確認・編集・2 ペイン一覧詳細を切り替えます。
    ///
    /// 責務: 2 ペイン選択状態同期、階層ナビゲーション、統合ツールバーアクション、PID 設定シート、削除確認を統括します。
    var body: some View {
        let filtered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: searchQuery)
        let selected = MacOSGarageSelectionState.resolvedSelectedVehicle(in: filtered, selectedID: selectedVehicleID)

        NavigationStack(path: $navigationState.path) {
            Group {
                if state.phase == .confirmingIdentification, let snapshot = state.pendingIdentification {
                    MacOSGarageIdentificationConfirmationView(
                        snapshot: snapshot,
                        unlinkedCandidates: VehicleProfileMergeFlow().unlinkedCandidateVehicles(in: state.vehicles),
                        isPersistenceBusy: state.isPersistenceBusy,
                        failureKey: state.failureKey,
                        send: send
                    )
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
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("macos-garage-screen")
        }
        .onAppear {
            synchronizeInitialSelection(filtered: filtered)
        }
        .onChange(of: state.vehicles) { _, vehicles in
            synchronizeVehiclesChange(vehicles)
        }
        .onChange(of: state.phase) { _, phase in
            reconcileNavigation(vehicles: state.vehicles, phase: phase)
        }
        .onChange(of: searchQuery) { _, newQuery in
            synchronizeSearchQueryChange(newQuery)
        }
        .onChange(of: externalSelectedVehicleID) { _, newID in
            adoptExternalSelection(newID)
        }
        .sheet(isPresented: pidSettingsBinding, onDismiss: presentPendingPIDExplorerIfNeeded) {
            pidSettingsSheet
        }
        .sheet(isPresented: $isPIDExplorerPresented) {
            pidExplorerSheet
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
                onSelect: { id in
                    selectedVehicleID = id
                    onSelectVehicle(id)
                }
            )
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(width: 1)
            MacOSGarageDetailPane(
                state: state,
                selectedVehicle: selected,
                send: send,
                onDelete: { deletionCandidate = $0 },
                onOpenAnalysisHub: onOpenAnalysisHub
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
            specificationLookup: state.specificationLookup,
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

    /// 現在 PID 設定シートを開いている対象車両の実験的 PID 収集フラグです。
    private var collectsExperimentalPIDsForActiveSheet: Bool {
        state.vehicles
            .first(where: { $0.id == state.pidSettingsVehicleID })?
            .collectsExperimentalPIDs ?? false
    }

    /// 現在表示中の PID 設定シート本体を構築します。
    private var pidSettingsSheet: some View {
        MacOSVehiclePIDSettingsView(
            items: state.pidSelectionItems,
            send: send,
            vehicleID: state.pidSettingsVehicleID,
            metricPreferences: state.metricPreferenceMap,
            isReprobingPIDs: state.isReprobingPIDs,
            pidReprobeErrorKey: state.pidReprobeErrorKey,
            pidReprobeNoticeKey: state.pidReprobeNoticeKey,
            showsExperimentalPIDs: showsExperimentalPIDs,
            collectsExperimentalPIDs: collectsExperimentalPIDsForActiveSheet,
            isConnectionActive: isConnectionActive,
            changeShowsExperimentalPIDs: changeShowsExperimentalPIDs,
            onExperimentalCollectionChanged: handleExperimentalCollectionChange,
            onOpenPIDExplorer: pidExplorer.map { explorer in
                { openPIDExplorer(using: explorer) }
            }
        )
        .environment(\.locale, locale)
    }

    /// 独自 PID 探索・数式ラボ（Screen #28）シート本体を構築します。
    @ViewBuilder
    private var pidExplorerSheet: some View {
        if let pidExplorer {
            VStack(spacing: 0) {
                HStack {
                    Text("pid_explorer.title")
                        .font(DesignTypographyTokens.sectionTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Spacer(minLength: 0)
                    Button("common.close") { isPIDExplorerPresented = false }
                        .keyboardShortcut(.cancelAction)
                        .accessibilityIdentifier("macos-pid-explorer-sheet-close")
                }
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.vertical, DesignSpacingTokens.md)
                .background(DesignColorTokens.backgroundElevated)
                Rectangle()
                    .fill(DesignColorTokens.separator)
                    .frame(height: 1)
                MacOSPIDExplorerView(
                    state: pidExplorer.state,
                    availableSessions: availableSessionsForPIDExplorer,
                    send: pidExplorer.send
                )
            }
            .frame(minWidth: 960, minHeight: 640)
            .environment(\.locale, locale)
        }
    }

    /// 対象車両のコンテキストを同期した上で独自 PID 探索・数式ラボシートを開きます。
    ///
    /// 責務: 表示対象車両の車両 ID・型式を `PIDExplorerModel` へ通知し、PID 設定シート閉鎖後に探索シートを表示します。
    private func openPIDExplorer(using explorer: PIDExplorerModel) {
        let targetVehicleID = state.pidSettingsVehicleID ?? selectedVehicleID
        let targetVehicle = targetVehicleID.flatMap { id in
            state.vehicles.first(where: { $0.id == id })
        }
        let modelCode = targetVehicle.flatMap(GaragePresentationContent.displayModelCode(for:))
            ?? targetVehicleID.flatMap { state.specialPIDModelCodeByVehicleID[$0] }
        explorer.send(.vehicleContextChanged(
            vehicleID: targetVehicleID,
            modelCode: modelCode
        ))
        if state.pidSettingsVehicleID != nil {
            pendingPIDExplorerOpen = true
            send(.pidSettingsClosed)
        } else {
            isPIDExplorerPresented = true
        }
    }

    /// PID 設定シートの閉鎖完了後に保留中の独自 PID 探索シートを表示します。
    ///
    /// 責務: macOS で連続シート表示の競合を避けるため、閉鎖完了時に遅延表示を実行します。
    private func presentPendingPIDExplorerIfNeeded() {
        guard pendingPIDExplorerOpen else { return }
        pendingPIDExplorerOpen = false
        isPIDExplorerPresented = true
    }

    /// PID 設定シートから実験的 PID 収集モードの切替を Application へ送出します。
    ///
    /// 責務: 対象車両が特定できている場合のみ `experimentalCollectionUpdated` を送出し、未特定時は `VehicleAnalysisPreferencesUpdateError.vehicleNotFound` を返します。
    /// - Parameters:
    ///   - isEnabled: 探索・収集モードを有効にする場合は `true`。
    ///   - completion: 永続化結果を受け取る完了コールバック。
    private func handleExperimentalCollectionChange(
        isEnabled: Bool,
        completion: @escaping @MainActor (Result<VehicleProfile, any Error>) -> Void
    ) {
        guard let vehicleID = state.pidSettingsVehicleID else {
            completion(.failure(VehicleAnalysisPreferencesUpdateError.vehicleNotFound))
            return
        }
        send(.experimentalCollectionUpdated(
            vehicleID: vehicleID,
            isEnabled: isEnabled,
            completion: completion
        ))
    }

    /// 削除確認アラートの表示バインディングです。
    private var deletionAlertBinding: Binding<Bool> {
        Binding(
            get: { deletionCandidate != nil },
            set: { if !$0 { deletionCandidate = nil } }
        )
    }

    /// 車両削除や画面段階切替に応じて Garage ナビゲーション経路を整合させます。
    ///
    /// 責務: 遷移不要になったスタックを整理します。
    /// - Parameters:
    ///   - vehicles: 最新の登録車両配列。
    ///   - phase: 現在の車両管理段階。
    private func reconcileNavigation(vehicles: [VehicleProfile], phase: VehicleManagementState.Phase) {
        let dismissesAllRoutes = phase == .confirmingIdentification || phase == .registering || phase == .editing
        navigationState.reconcile(
            availableVehicleIDs: Set(vehicles.map(\.id)),
            dismissesAllRoutes: dismissesAllRoutes
        )
    }

    /// 画面表示時に AppShell 側の選択車両を初期反映し、一覧再取得を要求します。
    ///
    /// 責務: 表示開始時の初期選択・階層ナビゲーション整合・一覧再読込を実行します。
    private func synchronizeInitialSelection(filtered: [VehicleProfile]) {
        selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
            in: filtered,
            selectedID: externalSelectedVehicleID ?? selectedVehicleID
        )
        reconcileNavigation(vehicles: state.vehicles, phase: state.phase)
        send(.refreshRequested)
    }

    /// 登録車両一覧の変化時にローカル選択と詳細ナビゲーションを整合させます。
    ///
    /// 責務: 車両追加・削除後の表示候補に合わせてローカル選択と詳細遷移先を更新します。
    private func synchronizeVehiclesChange(_ vehicles: [VehicleProfile]) {
        let nextFiltered = MacOSGarageSelectionState.filteredVehicles(in: vehicles, query: searchQuery)
        selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
            in: nextFiltered,
            selectedID: externalSelectedVehicleID ?? selectedVehicleID
        )
        reconcileNavigation(vehicles: vehicles, phase: state.phase)
    }

    /// 検索文字列変更時に候補内の選択を正規化し、検索クリア時は外部選択を優先復帰させます。
    ///
    /// 責務: 検索絞り込み中の表示整合を保ちつつ、検索解除時に AppShell 選択と再一致させます。
    private func synchronizeSearchQueryChange(_ newQuery: String) {
        let nextFiltered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: newQuery)
        let isCleared = newQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let preferredID = isCleared ? (externalSelectedVehicleID ?? selectedVehicleID) : selectedVehicleID
        selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
            in: nextFiltered,
            selectedID: preferredID
        )
    }

    /// サイドバーの車両セレクター変更を、検索絞り込みを壊さない範囲で反映します。
    ///
    /// 責務: 外部選択車両が現在の絞り込み結果に含まれる場合のみ Garage 側の選択を切り替えます。
    private func adoptExternalSelection(_ newID: VehicleID?) {
        guard let newID else { return }
        let nextFiltered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: searchQuery)
        if nextFiltered.contains(where: { $0.id == newID }) {
            selectedVehicleID = newID
        }
    }
}
#endif
