#if os(macOS)
import SwiftUI

/// 車両、メンテナンス状況、絞り込み、記録のリストをまとめる左ペインです。
struct MacOSMaintenanceSidebar: View {
    /// 整備の状態です。
    let state: MaintenanceState
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 記録の始め方シートを開く処理です。
    let onCreate: () -> Void

    /// 固定の上部と、スクロールする状況・記録のリストを縦に並べます。
    ///
    /// 責務: 左ペインの配置だけを行います。
    var body: some View {
        VStack(alignment: .leading, spacing: metrics.sidebarSpacing) {
            header
            vehiclePicker
            Button(action: onCreate) { Label("maintenance.create", systemImage: "plus").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(state.selectedVehicleID == nil)
            syncStatus
            ScrollView {
                LazyVStack(alignment: .leading, spacing: metrics.sidebarSpacing) {
                    MacOSMaintenanceDamageOverviewSection(
                        markers: state.unrepairedDamageMarkers,
                        metrics: metrics,
                        onSelect: { send(.editRequested($0)) }
                    )
                    MacOSMaintenanceDueSection(
                        statuses: state.dueStatuses,
                        catalog: state.catalog,
                        metrics: metrics,
                        onSelect: { send(.partHistoryRequested($0)) }
                    )
                    areaPicker
                    records
                }
            }
        }
        .padding(metrics.sidebarPadding)
        .background(.ultraThinMaterial)
    }

    /// 見出しと同期ボタンです。
    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text("sidebar.maintenance").font(.system(size: metrics.titleFontSize, weight: .bold, design: .rounded))
                Text("maintenance.subtitle").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { send(.refreshRequested) } label: { Image(systemName: "arrow.clockwise") }
                .disabled(state.phase == .syncing)
                .help("maintenance.sync")
        }
    }

    /// 車両の選択です。車両がなければ案内を出します。
    @ViewBuilder
    private var vehiclePicker: some View {
        if state.vehicles.isEmpty {
            Label("maintenance.vehicle.empty", systemImage: "car.badge.questionmark").foregroundStyle(.secondary)
        } else {
            Picker("maintenance.vehicle", selection: vehicleSelection) {
                ForEach(state.vehicles) { vehicle in
                    Text(vehicle.name.isEmpty ? vehicle.displayIdentifier : vehicle.name).tag(vehicle.id)
                }
            }
        }
    }

    /// 領域の絞り込みです。
    private var areaPicker: some View {
        Picker("maintenance.filter", selection: areaSelection) {
            Text("maintenance.filter.area.all").tag(String?.none)
            ForEach(state.catalog.areas, id: \.id) { area in
                Text(LocalizedStringKey(area.localizationKey)).tag(Optional(area.id))
            }
        }
    }

    /// 同期中の表示と、直近の失敗です。
    @ViewBuilder
    private var syncStatus: some View {
        if state.phase == .syncing {
            HStack { ProgressView().controlSize(.small); Text("maintenance.syncing") }
                .font(.caption).foregroundStyle(.secondary)
        } else if let failureKey = state.failureKey {
            Label(LocalizedStringKey(failureKey), systemImage: "exclamationmark.icloud")
                .font(.caption).foregroundStyle(.orange)
        }
    }

    /// 記録のカードです。1件もなければ案内を出します。
    @ViewBuilder
    private var records: some View {
        if state.visibleRecords.isEmpty {
            ContentUnavailableView("maintenance.empty.title", systemImage: "wrench.and.screwdriver")
                .padding(.top, 20)
        } else {
            ForEach(state.visibleRecords) { record in
                MacOSMaintenanceRecordCard(record: record, catalog: state.catalog, metrics: metrics) {
                    send(.editRequested(record.id))
                }
            }
        }
    }

    /// 現在の車両選択をMaintenance操作へ接続します。
    private var vehicleSelection: Binding<VehicleID> {
        Binding(
            get: { state.selectedVehicleID ?? state.vehicles.first?.id ?? VehicleID() },
            set: { send(.vehicleSelected($0)) }
        )
    }

    /// 現在の領域絞り込みをMaintenance操作へ接続します。
    private var areaSelection: Binding<String?> {
        Binding(get: { state.areaFilter }, set: { send(.areaFilterChanged($0)) })
    }
}
#endif
