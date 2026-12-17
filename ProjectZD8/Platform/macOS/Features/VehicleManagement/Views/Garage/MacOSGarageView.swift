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
    /// Application が公開する車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 車両管理状態に応じて識別確認・編集・2 ペイン一覧詳細を切り替えます。
    ///
    /// 責務: 2 ペイン選択状態同期、統合ツールバーアクション、PID 設定シート、削除確認を統括します。
    var body: some View {
        let filtered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: searchQuery)
        let selected = MacOSGarageSelectionState.resolvedSelectedVehicle(in: filtered, selectedID: selectedVehicleID)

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
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-garage-screen")
        .onAppear {
            selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
                in: filtered,
                selectedID: selectedVehicleID
            )
            send(.refreshRequested)
        }
        .onChange(of: state.vehicles) { _, _ in
            let nextFiltered = MacOSGarageSelectionState.filteredVehicles(in: state.vehicles, query: searchQuery)
            selectedVehicleID = MacOSGarageSelectionState.synchronizedSelectionID(
                in: nextFiltered,
                selectedID: selectedVehicleID
            )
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
                onDelete: { deletionCandidate = $0 }
            )
        }
    }

    /// 一覧表示時に統合ツールバーへ配置する操作ボタン群です。
    ///
    /// 責務: 選択車両の編集・PID 設定、一覧同期、新規追加ボタンを統合ツールバーへ接続します。
    /// - Parameter selected: 現在選択中の車両プロフィール。
    /// - Returns: ツールバー項目群。
    @ToolbarContentBuilder
    private func garageToolbar(selected: VehicleProfile?) -> some ToolbarContent {
        if state.editingVehicle == nil, state.phase != .confirmingIdentification {
            ToolbarItemGroup(placement: .primaryAction) {
                if let selected {
                    Button {
                        send(.editRequested(selected.id))
                    } label: {
                        Label("garage.edit", systemImage: "slider.horizontal.3")
                    }
                    Button {
                        send(.pidSettingsRequested(selected.id))
                    } label: {
                        Label("garage.pid_settings.open", systemImage: "waveform.path.ecg")
                    }
                }
                Button {
                    send(.refreshRequested)
                } label: {
                    Label("garage.refresh", systemImage: "arrow.clockwise")
                }
                Button {
                    send(.manualRegistrationRequested)
                } label: {
                    Label("garage.add_vehicle", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("macos-garage-add")
            }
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
}
#endif
