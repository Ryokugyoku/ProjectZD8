#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で車両別の整備記録の一覧・交換期限・未修理傷を表示し、記録の作成・編集を始めます。
struct IOSMaintenanceView: View {
    /// Maintenance が提供する一覧と編集状態です。
    let state: MaintenanceState
    /// 画面操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 上部設定歯車ボタン押下時に設定シートを開くクロージャです。
    var openSettings: () -> Void = {}
    /// 記録の始め方のシートを表示するかを示します。
    @State private var showsEntry = false
    /// シートを閉じた後に送る、選ばれた記録の始め方です。
    @State private var pendingRequest: MaintenanceEntryRequest?

    /// 一覧と、記録の始め方・入力・部品別履歴への遷移を描画します。
    ///
    /// 責務: 一覧セクションの配置、ツールバー導線、シートおよび全画面エディタの接続を統括します。
    var body: some View {
        let summary = MaintenancePresentationContent.summaryMetrics(
            records: state.records,
            selectedVehicleID: state.selectedVehicleID,
            dueStatuses: state.dueStatuses
        )
        ScrollView {
            LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                IOSMaintenanceVehiclePicker(
                    vehicles: state.vehicles,
                    selectedVehicleID: state.selectedVehicleID,
                    summary: summary,
                    onSelect: { send(.vehicleSelected($0)) }
                )
                IOSMaintenanceSyncBanner(state: state, onRetry: { send(.refreshRequested) })
                IOSMaintenanceDueStatusSection(
                    statuses: state.dueStatuses,
                    catalog: state.catalog,
                    onSelect: { send(.partHistoryRequested($0)) }
                )
                IOSMaintenanceDamageOverviewSection(
                    markers: state.unrepairedDamageMarkers,
                    onSelect: { send(.editRequested($0)) }
                )
                IOSMaintenanceAreaFilterBar(
                    areas: state.catalog.areas,
                    selectedAreaID: state.areaFilter,
                    onSelect: { send(.areaFilterChanged($0)) }
                )
                recordsSection
            }
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.top, DesignSpacingTokens.sm)
            .padding(.bottom, DesignSpacingTokens.xl)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .scrollIndicators(.hidden)
        .refreshable { send(.refreshRequested) }
        .navigationTitle("sidebar.maintenance")
        .navigationBarTitleDisplayMode(.large)
        .toolbar { maintenanceToolbar }
        .sheet(isPresented: $showsEntry, onDismiss: sendPendingRequest) { entrySheet }
        .sheet(isPresented: historyPresented) { historySheet }
        .fullScreenCover(isPresented: draftPresented) { editor }
        .accessibilityIdentifier("ios-maintenance")
    }

    /// 整備履歴見出しと記録カード一覧、または空状態カードです。
    private var recordsSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text("maintenance.history.list_title")
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer()
                Text("maintenance.record_count \(state.visibleRecords.count)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            .padding(.horizontal, DesignSpacingTokens.xs)

            if state.visibleRecords.isEmpty {
                ContentUnavailableView(
                    "maintenance.empty.title",
                    systemImage: "wrench.and.screwdriver",
                    description: Text("maintenance.empty.message")
                )
                .frame(maxWidth: .infinity, minHeight: 200)
                .padding(DesignSpacingTokens.lg)
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
            } else {
                LazyVStack(spacing: DesignSpacingTokens.md) {
                    ForEach(state.visibleRecords) { record in
                        IOSMaintenanceRecordCard(record: record, catalog: state.catalog) {
                            send(.editRequested(record.id))
                        }
                    }
                }
            }
        }
    }

    /// ナビゲーションバー左上の設定導線と右上の同期・新規作成アクション群です。
    @ToolbarContentBuilder
    private var maintenanceToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .tint(DesignColorTokens.accentCyan)
            .accessibilityLabel(Text("ios.navigation.settings"))
            .accessibilityIdentifier("ios-maintenance-settings-button")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button {
                send(.refreshRequested)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(MaintenancePresentationContent.isSyncing(state))
            .accessibilityLabel(Text("maintenance.sync"))

            Button {
                showsEntry = true
            } label: {
                Label("maintenance.create", systemImage: "plus")
            }
            .tint(DesignColorTokens.accentCyan)
            .disabled(state.selectedVehicleID == nil)
            .accessibilityIdentifier("ios-maintenance-create")
        }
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
            set: { _ in }
        )
    }
}
#endif
