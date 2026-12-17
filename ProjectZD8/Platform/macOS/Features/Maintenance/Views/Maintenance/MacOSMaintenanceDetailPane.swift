#if os(macOS)
import SwiftUI

/// macOS Maintenance の第 3 カラムで同期状態・交換期限・未修理傷概要・選択記録の閲覧詳細を表示します。
struct MacOSMaintenanceDetailPane: View {
    /// 現在の整備状態です。
    let state: MaintenanceState
    /// 右詳細ペインに表示中の選択記録です。
    let selectedRecord: MaintenanceRecord?
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 新規記録シートを開く処理です。
    let onCreate: () -> Void

    /// ステータスバナー・未修理傷/期限サマリー・選択記録の詳細または案内を表示します。
    ///
    /// 責務: 読み取り専用の記録詳細表示と、編集・削除への安全な導線を提供します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                statusBanner
                MacOSMaintenanceDamageOverviewSection(
                    markers: state.unrepairedDamageMarkers,
                    onSelect: { send(.recordSelected($0)) }
                )
                MacOSMaintenanceDueSection(
                    statuses: state.dueStatuses,
                    catalog: state.catalog,
                    onSelect: { send(.partHistoryRequested($0)) }
                )
                if let record = selectedRecord {
                    detailContent(for: record)
                } else {
                    MacOSMaintenanceOverview(
                        lastSynchronizedAt: state.lastSynchronizedAt,
                        canCreate: state.selectedVehicleID != nil,
                        onCreate: onCreate
                    )
                }
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: MacOSMaintenanceMetrics.detailMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
    }

    /// 一覧・同期状態または同期エラーのバナーです。
    @ViewBuilder
    private var statusBanner: some View {
        switch MaintenancePresentationContent.statusBanner(for: state) {
        case let .error(key):
            let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: "exclamationmark.icloud.fill")
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                Text(LocalizedStringKey(key))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Button("maintenance.sync.retry") { send(.refreshRequested) }
                    .buttonStyle(.bordered)
            }
            .padding(DesignSpacingTokens.md)
            .background(DesignColorTokens.destructiveRed.opacity(0.08), in: shape)
            .overlay {
                shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
            }
        case .syncing:
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView().controlSize(.small)
                Text("maintenance.syncing")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer()
            }
            .padding(DesignSpacingTokens.md)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
        case .synced, nil:
            EmptyView()
        }
    }

    /// 選択中記録のヒーローヘッダー、サマリーカード、詳細カード群、操作カードです。
    @ViewBuilder
    private func detailContent(for record: MaintenanceRecord) -> some View {
        heroHeaderCard(record)
        summaryMetadataCard(record)
        MacOSMaintenanceDetailCards(record: record, catalog: state.catalog)
        actionsCard(record)
    }

    /// 選択中記録のヒーロー見出しとカテゴリ/状態バッジ、編集ボタンです。
    private func heroHeaderCard(_ record: MaintenanceRecord) -> some View {
        let areaKey = MaintenancePresentationContent.primaryAreaLocalizationKey(for: record, catalog: state.catalog)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                MacOSMaintenanceRecordHeadlineText(record: record, catalog: state.catalog)
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.xs) {
                    if let areaKey {
                        pill(key: areaKey, color: DesignColorTokens.accentCyan)
                    }
                    if let damageStatus = record.damage?.status {
                        pill(key: damageStatus.localizationKey, color: damageStatus.macOSColor)
                    }
                    if MaintenanceRecordEditing.isInProgress(record.status) {
                        pill(key: "maintenance.status.in_progress", color: DesignColorTokens.warningPeakOrange)
                    }
                }
            }
            Spacer(minLength: DesignSpacingTokens.md)
            Button {
                send(.editRequested(record.id))
            } label: {
                Label("maintenance.edit", systemImage: "pencil")
            }
            .buttonStyle(.bordered)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 実施日・走行距離・費用・実施者のメタデータカードです。
    private func summaryMetadataCard(_ record: MaintenanceRecord) -> some View {
        HStack(spacing: DesignSpacingTokens.lg) {
            metadataCell(titleKey: "maintenance.field.performed_at") {
                Text(record.performedAt, format: .dateTime.year().month().day())
                    .designNumericFont(DesignTypographyTokens.cardTitle)
            }
            if let km = record.odometerKilometers {
                verticalDivider
                metadataCell(titleKey: "maintenance.field.odometer") {
                    MacOSMaintenanceDistanceText(kilometers: km)
                        .designNumericFont(DesignTypographyTokens.cardTitle)
                }
            }
            if let cost = record.totalCost {
                verticalDivider
                metadataCell(titleKey: "maintenance.field.total_cost") {
                    MacOSMaintenanceCostText(cost: cost)
                        .designNumericFont(DesignTypographyTokens.cardTitle)
                }
            }
            verticalDivider
            metadataCell(titleKey: "maintenance.field.performer") {
                performerText(record.performer)
                    .font(DesignTypographyTokens.cardTitle)
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 編集・削除アクションカードです。
    private func actionsCard(_ record: MaintenanceRecord) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button {
                send(.editRequested(record.id))
            } label: {
                Label("maintenance.edit", systemImage: "pencil")
            }
            .buttonStyle(.bordered)

            Spacer()

            Button(role: .destructive) {
                send(.deleteRequested(record.id))
            } label: {
                Label("maintenance.delete", systemImage: "trash")
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.destructiveRed)
        }
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 実施者テキストを返します。
    @ViewBuilder
    private func performerText(_ performer: MaintenancePerformer) -> some View {
        if MaintenanceRecordEditing.isShop(performer) {
            let shop = MaintenanceRecordEditing.shopName(performer)
            if shop.isEmpty {
                Text("maintenance.performer.shop")
            } else {
                Text(shop)
            }
        } else {
            Text("maintenance.performer.self")
        }
    }

    /// メタデータ 1 セルを構築します。
    private func metadataCell<Value: View>(
        titleKey: LocalizedStringKey,
        @ViewBuilder value: () -> Value
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            value()
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// バッジピルを描画します。
    private func pill(key: String, color: Color) -> some View {
        Text(LocalizedStringKey(key))
            .font(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule(style: DesignRadiusTokens.cornerStyle))
    }

    /// 縦区切り線です。
    private var verticalDivider: some View {
        Rectangle().fill(DesignColorTokens.separatorSubtle).frame(width: 1, height: 32)
    }
}
#endif
