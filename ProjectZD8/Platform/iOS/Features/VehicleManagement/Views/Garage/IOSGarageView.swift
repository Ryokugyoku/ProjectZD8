#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で登録車両の一覧・サマリー・新規追加・編集・PID 設定導線を表示します。
struct IOSGarageView: View {
    /// 削除確認中の車両です。
    @State private var deletionCandidate: VehicleProfile? = nil
    /// 車両コンディション・性能総括へ遷移中の車両識別子です。
    @State private var conditionSummaryVehicleID: VehicleID? = nil
    /// Application が公開する車両管理状態です。
    let state: VehicleManagementState
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void
    /// 車両コンディション・性能総括の公開状態です。
    let vehicleConditionSummaryState: VehicleConditionSummaryState
    /// 車両コンディション・性能総括の操作通知先です。
    let sendVehicleConditionSummary: (VehicleConditionSummaryAction) -> Void

    /// 登録車両一覧または登録・編集エディタを表示します。
    ///
    /// 責務: `editingVehicle` 状態に応じた画面切替、総括遷移、ツールバー導線、PID 設定シート、削除確認を統括します。
    var body: some View {
        Group {
            if let vehicle = state.editingVehicle,
               state.phase == .registering || state.phase == .editing {
                editorView(for: vehicle)
            } else {
                garageContent
            }
        }
        .navigationDestination(item: $conditionSummaryVehicleID) { vehicleID in
            IOSVehicleConditionSummaryView(
                vehicleID: vehicleID,
                state: vehicleConditionSummaryState,
                send: sendVehicleConditionSummary
            )
        }
        .onChange(of: Set(state.vehicles.map(\.id))) { _, availableIDs in
            reconcileConditionSummary(availableVehicleIDs: availableIDs)
        }
        .onChange(of: state.phase) { _, phase in
            if phase == .registering || phase == .editing {
                dismissConditionSummaryIfNeeded()
            }
        }
    }

    /// 車両一覧のメインスクロール画面です。
    private var garageContent: some View {
        let summaryMetrics = GaragePresentationContent.summaryMetrics(
            vehicles: state.vehicles,
            activityByVehicleID: state.activityByVehicleID
        )
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                IOSGarageStatusBanner(state: state, send: send)
                IOSGarageSummarySection(metrics: summaryMetrics)
                vehicleListSection
            }
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.top, DesignSpacingTokens.sm)
            .padding(.bottom, DesignSpacingTokens.xl)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .refreshable { send(.refreshRequested) }
        .navigationTitle("garage.title")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            garageToolbar
        }
        .accessibilityIdentifier("ios-garage-screen")
        .sheet(isPresented: pidSettingsBinding) {
            IOSVehiclePIDSettingsView(items: state.pidSelectionItems, send: send)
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

    /// 読込中・空状態・車両カード群を切り替える一覧本体です。
    @ViewBuilder
    private var vehicleListSection: some View {
        if state.vehicles.isEmpty, state.phase == .loading {
            ProgressView("garage.status.loading")
                .controlSize(.large)
                .frame(maxWidth: .infinity)
                .padding(.vertical, DesignSpacingTokens.xl)
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else if state.vehicles.isEmpty {
            ContentUnavailableView(
                "garage.empty.title",
                systemImage: "car.side",
                description: Text("garage.empty.description")
            )
            .frame(maxWidth: .infinity, minHeight: 220)
            .padding(DesignSpacingTokens.lg)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        } else {
            LazyVStack(spacing: DesignSpacingTokens.md) {
                ForEach(state.vehicles) { vehicle in
                    IOSGarageVehicleCard(
                        vehicle: vehicle,
                        activity: state.activityByVehicleID[vehicle.id] ?? VehicleActivitySummary(),
                        specialModelCode: state.specialPIDModelCodeByVehicleID[vehicle.id],
                        send: send,
                        onDelete: { deletionCandidate = $0 },
                        onOpenConditionSummary: { conditionSummaryVehicleID = $0.id }
                    )
                }
            }
        }
    }

    /// ナビゲーションバー右上の同期・車両追加アクション群です。
    @ToolbarContentBuilder
    private var garageToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                send(.refreshRequested)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .accessibilityLabel("garage.refresh")

            Button {
                send(.manualRegistrationRequested)
            } label: {
                Label("garage.add_vehicle", systemImage: "plus")
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("ios-garage-add")
        }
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

    /// 登録車両一覧の変化に追従し、削除された車両の総括画面を安全にポップします。
    ///
    /// 責務: 遷移先車両が一覧から消滅した場合に遷移状態を解除し、総括モデルの実行中処理を破棄します。
    /// - Parameter availableVehicleIDs: 現在有効な登録車両識別子の集合。
    private func reconcileConditionSummary(availableVehicleIDs: Set<VehicleID>) {
        guard let targetID = conditionSummaryVehicleID,
              !availableVehicleIDs.contains(targetID) else {
            return
        }
        dismissConditionSummaryIfNeeded()
    }

    /// 現在開いている車両コンディション・性能総括を閉じ、必要に応じ `.dismissed` を送出します。
    ///
    /// 責務: 車両編集や車両削除に伴う強制ポップ時に総括状態のクリーンアップを保証します。
    private func dismissConditionSummaryIfNeeded() {
        guard let targetID = conditionSummaryVehicleID else { return }
        conditionSummaryVehicleID = nil
        if vehicleConditionSummaryState.selectedVehicleID == targetID {
            sendVehicleConditionSummary(.dismissed)
        }
    }

    /// 編集画面を現在状態の関連属性と接続して生成します。
    ///
    /// 責務: ドラフト保護用セッション ID・写真世代・保存中状態・エラーキー・手動追加フラグをエディタへ引き渡します。
    /// - Parameter vehicle: 編集対象プロフィール。
    /// - Returns: 編集画面ビュー。
    private func editorView(for vehicle: VehicleProfile) -> some View {
        IOSVehicleEditorView(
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
}
#endif
