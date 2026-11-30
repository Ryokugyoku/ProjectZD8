#if os(iOS)
import SwiftUI

/// iPhoneで車両別の整備記録の一覧・メンテナンス状況を見て、記録を始めます。
struct IOSMaintenanceView: View {
    /// Maintenanceが提供する一覧と編集状態です。
    let state: MaintenanceState
    /// 画面操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 記録の始め方のシートを表示するかを示します。
    @State private var showsEntry = false
    /// シートを閉じた後に送る、選ばれた記録の始め方です。
    @State private var pendingRequest: MaintenanceEntryRequest?

    /// 一覧と、記録の始め方・入力・部品別履歴への遷移を描画します。
    ///
    /// 責務: 一覧の配置と、シート・全画面表示の接続だけを行います。
    var body: some View {
        NavigationStack {
            list
                .navigationTitle("sidebar.maintenance")
                .toolbar { syncToolbar }
                .safeAreaInset(edge: .bottom) { createButton }
                .sheet(isPresented: $showsEntry, onDismiss: sendPendingRequest) { entrySheet }
                .sheet(isPresented: historyPresented) { historySheet }
                .fullScreenCover(isPresented: draftPresented) { editor }
        }
        .accessibilityIdentifier("ios-maintenance")
    }

    /// 車両選択・状況・絞り込み・記録カードを縦に並べる一覧です。
    private var list: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: IOSMaintenanceMetrics.sectionSpacing) {
                IOSMaintenanceVehiclePicker(
                    vehicles: state.vehicles,
                    selectedVehicleID: state.selectedVehicleID,
                    onSelect: { send(.vehicleSelected($0)) }
                )
                IOSMaintenanceSyncBanner(phase: state.phase, failureKey: state.failureKey)
                IOSMaintenanceDamageOverviewSection(
                    markers: state.unrepairedDamageMarkers,
                    onSelect: { send(.editRequested($0)) }
                )
                IOSMaintenanceDueStatusSection(
                    statuses: state.dueStatuses,
                    catalog: state.catalog,
                    onSelect: { send(.partHistoryRequested($0)) }
                )
                IOSMaintenanceAreaFilterBar(
                    areas: state.catalog.areas,
                    selectedAreaID: state.areaFilter,
                    onSelect: { send(.areaFilterChanged($0)) }
                )
                records
            }
            .padding(IOSMaintenanceMetrics.screenPadding)
        }
        .refreshable { send(.refreshRequested) }
    }

    /// 記録カードの並びか、空の時の案内です。
    @ViewBuilder
    private var records: some View {
        if state.visibleRecords.isEmpty {
            ContentUnavailableView(
                "maintenance.empty.title",
                systemImage: "wrench.and.screwdriver",
                description: Text("maintenance.empty.message")
            )
        } else {
            ForEach(state.visibleRecords) { record in
                IOSMaintenanceRecordCard(record: record, catalog: state.catalog) {
                    send(.editRequested(record.id))
                }
            }
        }
    }

    /// 同期の操作を置くツールバーです。
    @ToolbarContentBuilder
    private var syncToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { send(.refreshRequested) } label: { Image(systemName: "arrow.clockwise") }
                .disabled(state.phase == .syncing)
                .accessibilityLabel(Text("maintenance.sync"))
        }
    }

    /// 画面下の大きな「記録する」ボタンです。
    private var createButton: some View {
        Button { showsEntry = true } label: {
            Label("maintenance.create", systemImage: "plus")
                .frame(maxWidth: .infinity, minHeight: IOSMaintenanceMetrics.createButtonHeight)
        }
        .buttonStyle(.borderedProminent)
        .tint(.cyan)
        .disabled(state.selectedVehicleID == nil)
        .padding(IOSMaintenanceMetrics.createButtonInset)
        .background(.bar)
        .accessibilityIdentifier("ios-maintenance-create")
    }

    /// 記録の始め方のシートです。
    private var entrySheet: some View {
        IOSMaintenanceEntryView(
            recentShortcuts: state.recentShortcuts,
            catalog: state.catalog,
            onSelect: { request in
                pendingRequest = request
                showsEntry = false
            }
        )
    }

    /// 部品別履歴のシートです。
    private var historySheet: some View {
        IOSMaintenancePartHistoryView(
            partID: state.historyPartID,
            entries: state.partHistory,
            catalog: state.catalog,
            onClose: { send(.partHistoryRequested(nil)) }
        )
    }

    /// 入力の全画面表示です。確認の alert も入力の側に付けます。
    private var editor: some View {
        IOSMaintenanceEditorView(state: state, send: send)
    }

    /// 閉じた記録の始め方のシートで選ばれた入口を、入力の開始として送ります。
    private func sendPendingRequest() {
        guard let request = pendingRequest else { return }
        pendingRequest = nil
        send(.createRequested(request))
    }

    /// 部品別履歴の表示状態を `historyPartID` へ結ぶ Binding です。
    private var historyPresented: Binding<Bool> {
        Binding(
            get: { state.historyPartID != nil },
            set: { if !$0 { send(.partHistoryRequested(nil)) } }
        )
    }

    /// 入力の表示状態を `draft` の有無へ結ぶ Binding です。取り消しは入力画面のボタンから送ります。
    private var draftPresented: Binding<Bool> {
        Binding(
            get: { state.draft != nil },
            set: { _ in
                // 閉じる操作は入力画面のボタンから Action で送るため、ここでは何もしない。
            }
        )
    }
}
#endif
