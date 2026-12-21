#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS Maintenance の第 2 カラム（276pt）で車両選択・検索・領域フィルタ・交換期限サマリー・記録一覧を表示します。
struct MacOSMaintenanceSidebarList: View {
    /// 現在の整備状態です。
    let state: MaintenanceState
    /// 検索・フィルタ適用済みの整備記録一覧です。
    let records: [MaintenanceRecord]
    /// 右詳細ペインに表示している選択中記録 ID です。
    let selectedRecordID: MaintenanceRecordID?
    /// 検索クエリのバインディングです。
    @Binding var searchQuery: String
    /// 操作の通知先です。
    let send: (MaintenanceAction) -> Void
    /// 領域フィルタの横スクロールフェード状態です。
    @State private var areaFilterFadeState = MacOSMaintenanceHorizontalScrollFadeState.none

    /// 車両選択、検索バー、フィルタ、緊急交換期限バー、整備記録一覧を縦に並べます。
    ///
    /// 責務: 一覧の絞り込みと閲覧対象記録の切り替えを提供します。
    var body: some View {
        VStack(spacing: 0) {
            topControls
            hairlineDivider
            if let urgent = MaintenancePresentationContent.urgentDueStatus(in: state.dueStatuses),
               urgent.level != .ok {
                urgentDueBar(urgent)
                hairlineDivider
            }
            listBody
        }
        .frame(width: MacOSMaintenanceMetrics.sidebarWidth)
        .frame(maxHeight: .infinity)
        .background(DesignColorTokens.backgroundElevated)
    }

    /// 車両セレクタ、検索バー、領域フィルタチップをまとめる上部ヘッダーです。
    private var topControls: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            vehicleSelector
            searchField
            areaFilterBar
        }
        .padding(DesignSpacingTokens.md)
    }

    /// 対象車両セレクタです。
    @ViewBuilder
    private var vehicleSelector: some View {
        if state.vehicles.isEmpty {
            Label("maintenance.vehicle.empty", systemImage: "car.badge.questionmark")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        } else {
            Picker("maintenance.vehicle", selection: vehicleSelection) {
                ForEach(state.vehicles) { vehicle in
                    Text(MaintenancePresentationContent.displayVehicleName(for: vehicle) ?? "")
                        .tag(vehicle.id)
                }
            }
            .labelsHidden()
        }
    }

    /// 検索入力フィールドです。
    private var searchField: some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "magnifyingglass")
                .font(DesignTypographyTokens.footnote)
                .foregroundStyle(DesignColorTokens.textSecondary)
            TextField("maintenance.search.placeholder", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(DesignTypographyTokens.subheadline)
            if !searchQuery.isEmpty {
                Button { searchQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("maintenance.close"))
                .help("maintenance.close")
            }
        }
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 6)
        .background(DesignColorTokens.backgroundSecondary, in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
    }

    /// 領域フィルタの横スクロールチップ列です。
    private var areaFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DesignSpacingTokens.xs) {
                filterChip(titleKey: "maintenance.filter.area.all", areaID: nil)
                ForEach(state.catalog.areas, id: \.id) { area in
                    filterChip(titleKey: area.localizationKey, areaID: area.id)
                }
            }
        }
        .onScrollGeometryChange(for: MacOSMaintenanceHorizontalScrollFadeState.self) { geometry in
            MacOSMaintenanceHorizontalScrollFadeState.resolve(
                offsetX: geometry.visibleRect.minX + geometry.contentInsets.leading,
                visibleWidth: geometry.visibleRect.width,
                contentWidth: geometry.contentSize.width,
                fadeWidth: MacOSMaintenanceMetrics.areaFilterFadeWidth
            )
        } action: { _, nextState in
            areaFilterFadeState = nextState
        }
        .mask {
            LinearGradient(
                stops: areaFilterFadeState.stops.map {
                    Gradient.Stop(color: .black.opacity($0.opacity), location: $0.location)
                },
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    /// 1 件の領域フィルタチップです。
    private func filterChip(titleKey: String, areaID: String?) -> some View {
        let isSelected = state.areaFilter == areaID
        let shape = Capsule(style: DesignRadiusTokens.cornerStyle)
        return Button { send(.areaFilterChanged(areaID)) } label: {
            Text(LocalizedStringKey(titleKey))
                .font(DesignTypographyTokens.caption.weight(isSelected ? .semibold : .medium))
                .foregroundStyle(isSelected ? Color.white : DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 4)
                .background(
                    isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.backgroundSecondary,
                    in: shape
                )
        }
        .buttonStyle(.plain)
    }

    /// 最優先の交換期限アラート行です。タップで部品別履歴シートを開きます。
    private func urgentDueBar(_ status: MaintenanceDueStatus) -> some View {
        Button { send(.partHistoryRequested(status.partID)) } label: {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: status.level.macOSSymbolName)
                    .foregroundStyle(status.level.macOSColor)
                VStack(alignment: .leading, spacing: 1) {
                    if let key = state.catalog.part(for: status.partID)?.localizationKey {
                        Text(LocalizedStringKey(key))
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.textPrimary)
                            .lineLimit(1)
                    }
                    urgentRemainingLabel(status)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(status.level.macOSColor)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .background(status.level.macOSColor.opacity(0.10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 緊急期限の残り距離または日数テキストです。
    @ViewBuilder
    private func urgentRemainingLabel(_ status: MaintenanceDueStatus) -> some View {
        if let distance = MaintenanceDueRemainingDescription.distance(for: status) {
            MacOSMaintenanceDueRemainingLabel(remaining: distance)
        } else if let days = MaintenanceDueRemainingDescription.days(for: status) {
            MacOSMaintenanceDueRemainingLabel(remaining: days)
        } else {
            Text(LocalizedStringKey(status.level.localizationKey))
        }
    }

    /// 記録一覧または空状態表示です。
    @ViewBuilder
    private var listBody: some View {
        if records.isEmpty {
            ContentUnavailableView(
                state.visibleRecords.isEmpty ? "maintenance.empty.title" : "maintenance.search.empty",
                systemImage: state.visibleRecords.isEmpty ? "wrench.and.screwdriver" : "magnifyingglass"
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(DesignSpacingTokens.md)
        } else {
            ScrollView {
                LazyVStack(spacing: DesignSpacingTokens.xs) {
                    ForEach(records) { record in
                        recordRow(record)
                    }
                }
                .padding(DesignSpacingTokens.sm)
            }
        }
    }

    /// 左ペイン内の 1 件分の整備記録選択行を構築します。
    private func recordRow(_ record: MaintenanceRecord) -> some View {
        let isSelected = record.id == selectedRecordID
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        let areaKey = MaintenancePresentationContent.primaryAreaLocalizationKey(for: record, catalog: state.catalog)
        return Button {
            send(.recordSelected(record.id))
        } label: {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(record.performedAt, format: .dateTime.year().month().day())
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: DesignSpacingTokens.xs)
                    if let areaKey {
                        Text(LocalizedStringKey(areaKey))
                            .font(DesignTypographyTokens.caption.weight(.medium))
                            .foregroundStyle(DesignColorTokens.accentCyan)
                            .padding(.horizontal, DesignSpacingTokens.xs)
                            .padding(.vertical, 1)
                            .background(DesignColorTokens.accentCyan.opacity(0.12), in: Capsule())
                    }
                }
                MacOSMaintenanceRecordHeadlineText(record: record, catalog: state.catalog)
                    .font(DesignTypographyTokens.callout.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .lineLimit(1)
                rowMetaLine(record, isSelected: isSelected)
            }
            .padding(.horizontal, DesignSpacingTokens.md)
            .padding(.vertical, DesignSpacingTokens.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? DesignColorTokens.accentCyan.opacity(0.14) : Color.clear,
                in: shape
            )
            .overlay {
                if isSelected {
                    shape.strokeBorder(DesignColorTokens.accentCyan.opacity(0.35), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("macos-maintenance-record-\(record.id.rawValue.uuidString)")
    }

    /// 走行距離・傷状態・作業中を示す 3 行目です。
    private func rowMetaLine(_ record: MaintenanceRecord, isSelected: Bool) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let odometer = record.odometerKilometers {
                MacOSMaintenanceDistanceText(kilometers: odometer)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            }
            if let status = record.damage?.status {
                Label(LocalizedStringKey(status.localizationKey), systemImage: "exclamationmark.triangle.fill")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(status.macOSColor)
            }
            if MaintenanceRecordEditing.isInProgress(record.status) {
                Text("maintenance.status.in_progress")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }
            Spacer(minLength: 0)
        }
    }

    /// 車両選択を型付き操作へ接続する Binding です。
    private var vehicleSelection: Binding<VehicleID> {
        Binding(
            get: { state.selectedVehicleID ?? state.vehicles.first?.id ?? VehicleID() },
            set: { send(.vehicleSelected($0)) }
        )
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle()
            .fill(DesignColorTokens.separator)
            .frame(height: 1)
    }
}
#endif
