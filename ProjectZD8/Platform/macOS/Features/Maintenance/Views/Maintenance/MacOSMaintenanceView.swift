#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で車両別の整備記録を 3 カラム List-Detail 構成で一覧・閲覧し、保護付きシートで編集します。
struct MacOSMaintenanceView: View {
    /// 検索フィールドの入力文字列です。
    @State private var searchQuery = ""
    /// 記録の始め方シートを表示するかを示します。
    @State private var showsEntrySheet = false
    /// 入口シートを完全に閉じた後に開始する新規作成要求です。
    @State private var pendingEntryRequest: MaintenanceEntryRequest?
    /// Maintenance が提供する一覧と編集状態です。
    let state: MaintenanceState
    /// 画面操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 第 2 カラム一覧と第 3 カラム閲覧詳細を並べ、統合ツールバー・シート・排他アラートを接続します。
    ///
    /// 責務: `NavigationSplitView` の二重ネストを行わずに 3 カラム表現を実現し、未保存編集を構造と状態双方で保護します。
    var body: some View {
        let filtered = MacOSMaintenanceSelectionState.filteredRecords(in: state, query: searchQuery)
        let selected = MacOSMaintenanceSelectionState.resolvedSelectedRecord(
            in: filtered,
            selectedID: state.selectedRecordID
        )

        HStack(spacing: 0) {
            MacOSMaintenanceSidebarList(
                state: state,
                records: filtered,
                selectedRecordID: selected?.id,
                searchQuery: $searchQuery,
                send: send
            )
            Rectangle()
                .fill(DesignColorTokens.separator)
                .frame(width: 1)
            MacOSMaintenanceDetailPane(
                state: state,
                selectedRecord: selected,
                send: send,
                onCreate: { showsEntrySheet = true }
            )
        }
        .navigationTitle("sidebar.maintenance")
        .toolbar { maintenanceToolbar(selected: selected) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-maintenance")
        .onAppear { synchronizeSelection() }
        .onChange(of: state.records) { _, _ in synchronizeSelection() }
        .onChange(of: state.selectedVehicleID) { _, _ in synchronizeSelection() }
        .onChange(of: state.areaFilter) { _, _ in synchronizeSelection() }
        .onChange(of: searchQuery) { _, _ in synchronizeSelection() }
        .sheet(isPresented: $showsEntrySheet, onDismiss: sendPendingEntryRequest) {
            MacOSMaintenanceEntrySheet(state: state) { request in
                pendingEntryRequest = request
                showsEntrySheet = false
            }
        }
        .sheet(isPresented: historyPresented) { historySheet }
        .sheet(isPresented: draftPresented) {
            MacOSMaintenanceEditorView(state: state, send: send)
                .interactiveDismissDisabled(state.draft?.hasUnsavedChanges == true)
        }
        .alert(
            Text(LocalizedStringKey(state.pendingConfirmation?.titleKey ?? "")),
            isPresented: parentConfirmationPresented,
            presenting: state.pendingConfirmation
        ) { confirmation in
            Button(LocalizedStringKey(confirmation.actionKey), role: .destructive) { send(.confirmationAccepted) }
            Button(LocalizedStringKey(confirmation.dismissKey), role: .cancel) { send(.confirmationDismissed) }
        } message: { confirmation in
            Text(LocalizedStringKey(confirmation.messageKey))
        }
    }

    /// 統合ツールバーに配置する編集・同期・新規作成ボタン群です。
    @ToolbarContentBuilder
    private func maintenanceToolbar(selected: MaintenanceRecord?) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if let selected {
                Button {
                    send(.editRequested(selected.id))
                } label: {
                    Label("maintenance.edit", systemImage: "pencil")
                }
                .help("maintenance.edit")
                .accessibilityIdentifier("macos-maintenance-edit")
            }
            Button {
                send(.refreshRequested)
            } label: {
                Label("maintenance.sync", systemImage: "arrow.clockwise")
            }
            .disabled(MaintenancePresentationContent.isSyncing(state))

            Button {
                showsEntrySheet = true
            } label: {
                Label("maintenance.create", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.selectedVehicleID == nil)
            .accessibilityIdentifier("macos-maintenance-create")
        }
    }

    /// 部品別履歴のシートの中身です。
    @ViewBuilder
    private var historySheet: some View {
        if let partID = state.historyPartID {
            MacOSMaintenancePartHistoryView(
                partID: partID,
                entries: state.partHistory,
                catalog: state.catalog
            ) { send(.partHistoryRequested(nil)) }
        }
    }

    /// 入口シートが完全に閉じた後に、選択された新規作成要求を送出します。
    private func sendPendingEntryRequest() {
        guard let request = pendingEntryRequest else { return }
        pendingEntryRequest = nil
        send(.createRequested(request))
    }

    /// 選択中記録 ID を絞り込み結果へ正規化します（編集中はスキップします）。
    private func synchronizeSelection() {
        guard state.draft == nil else { return }
        let nextFiltered = MacOSMaintenanceSelectionState.filteredRecords(in: state, query: searchQuery)
        let target = MacOSMaintenanceSelectionState.synchronizedSelectionID(
            in: nextFiltered,
            selectedID: state.selectedRecordID
        )
        if target != state.selectedRecordID {
            send(.recordSelected(target))
        }
    }

    /// 親詳細側のみ有効にする排他確認アラート Binding です（シート表示中はシート側が担当します）。
    private var parentConfirmationPresented: Binding<Bool> {
        Binding(
            get: { state.draft == nil && state.pendingConfirmation != nil },
            set: { if !$0 && state.draft == nil { send(.confirmationDismissed) } }
        )
    }

    /// 編集シートの表示状態を `state.draft` の有無へ結ぶ Binding です。
    private var draftPresented: Binding<Bool> {
        Binding(
            get: { state.draft != nil },
            set: { isPresented in
                if !isPresented, state.draft != nil {
                    send(.editingCancelled)
                }
            }
        )
    }

    /// 部品別履歴の表示対象がある間だけシートを表示する Binding です。
    private var historyPresented: Binding<Bool> {
        Binding(
            get: { state.historyPartID != nil },
            set: { if !$0 { send(.partHistoryRequested(nil)) } }
        )
    }
}
#endif
