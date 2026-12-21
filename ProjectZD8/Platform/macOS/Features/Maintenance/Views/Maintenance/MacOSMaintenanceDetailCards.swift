#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS Maintenance 詳細ペインで選択中整備記録の作業項目・締結トルク・損傷・写真・メモを描画します。
struct MacOSMaintenanceDetailCards: View {
    /// 表示対象の整備記録です。
    let record: MaintenanceRecord
    /// 部品やフィールドの表示名を引くカタログです。
    let catalog: MaintenanceCatalog

    /// 記録に含まれる各詳細カード群を順に並べます。
    ///
    /// 責務: 作業明細・締結チェック・オーバーホール段階・損傷詳細・写真ギャラリー・メモを読み取り専用カードとして表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
            if !record.workItems.isEmpty {
                workItemsCard
            }
            if !record.fastenerGroups.isEmpty {
                fastenersCard
            }
            if !record.overhaulStageChecks.isEmpty {
                overhaulCard
            }
            if let damage = record.damage {
                damageCard(damage)
            }
            if !record.photos.isEmpty {
                photosCard
            }
            if !record.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                notesCard
            }
        }
    }

    /// 交換部品・作業項目カードです。
    private var workItemsCard: some View {
        sectionCard(
            titleKey: "maintenance.section.work_items",
            trailing: "\(record.workItems.count)"
        ) {
            ForEach(Array(record.workItems.enumerated()), id: \.element.id) { index, item in
                if index > 0 { hairlineDivider }
                workItemRow(item)
            }
        }
    }

    /// 1 件分の作業項目行です。
    private func workItemRow(_ item: MaintenanceWorkItem) -> some View {
        let label = MaintenanceWorkItemLabel.make(item: item, catalog: catalog)
        let summaries = MaintenanceFieldValueSummary.entries(
            partID: item.partID,
            workType: item.workType,
            fieldValues: item.fieldValues,
            catalog: catalog
        )
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack {
                if let key = label.partLocalizationKey {
                    Text(LocalizedStringKey(key)).font(DesignTypographyTokens.cardTitle)
                } else {
                    Text(label.customPartName).font(DesignTypographyTokens.cardTitle)
                }
                Spacer()
                Text(LocalizedStringKey(item.workType.localizationKey))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            ForEach(summaries, id: \.fieldID) { entry in
                MacOSMaintenancePartHistoryValue(entry: entry)
            }
            if let nextDue = item.nextDue {
                nextDueLabel(nextDue)
            }
            if let cost = item.cost {
                itemCostRow(cost)
            }
            if !item.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(item.notes)
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// 次回交換目安の 1 行表示です。
    private func nextDueLabel(_ interval: MaintenanceInterval) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text("maintenance.field.next_due")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            if let km = interval.kilometers {
                MacOSMaintenanceDistanceText(kilometers: km)
                    .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
            if let months = interval.months {
                Text("maintenance.interval.months \(months)")
                    .designNumericFont(DesignTypographyTokens.caption.weight(.medium))
                    .foregroundStyle(DesignColorTokens.accentCyan)
            }
        }
    }

    /// 作業項目の個別費用をラベル付きで 1 行表示します。
    private func itemCostRow(_ cost: Decimal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.sm) {
            Text("maintenance.field.item_cost")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .frame(width: MacOSMaintenanceMetrics.fieldLabelWidth, alignment: .leading)
            MacOSMaintenanceCostText(cost: cost)
                .designNumericFont(DesignTypographyTokens.callout)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
        }
    }

    /// 締付トルク・ファスナーチェックカードです。
    private var fastenersCard: some View {
        let torque = MaintenancePresentationContent.torqueSummary(for: record)
        let trailing = "\(torque.checkedCount) / \(torque.totalCount)"
        return sectionCard(titleKey: "maintenance.section.fasteners", trailing: trailing) {
            ForEach(Array(record.fastenerGroups.enumerated()), id: \.element.id) { index, group in
                if index > 0 { hairlineDivider }
                fastenerGroupRow(group)
            }
        }
    }

    /// 1 部位分の締結グループ行です。
    private func fastenerGroupRow(_ group: MaintenanceFastenerGroup) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(group.name.isEmpty ? "-" : group.name)
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            ForEach(group.installations) { evidence in
                HStack {
                    Image(systemName: evidence.tightenedAt == nil ? "circle" : "checkmark.circle.fill")
                        .foregroundStyle(
                            evidence.tightenedAt == nil
                                ? DesignColorTokens.textSecondary
                                : DesignColorTokens.connectedGreen
                        )
                    Text(evidence.position)
                        .font(DesignTypographyTokens.body)
                    Spacer()
                    if let torque = evidence.torqueNewtonMeters {
                        Text("\(torque.formatted(.number.precision(.fractionLength(0...2)))) Nm")
                            .designNumericFont(DesignTypographyTokens.callout.weight(.semibold))
                    }
                }
            }
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
    }

    /// オーバーホール段階カードです。
    private var overhaulCard: some View {
        let summary = MaintenanceOverhaulProgress.summary(of: record.overhaulStageChecks)
        return sectionCard(
            titleKey: "maintenance.section.overhaul_stages",
            trailing: "\(summary.completedCount) / \(summary.totalCount)"
        ) {
            ForEach(Array(MaintenanceOverhaulStage.allCases.enumerated()), id: \.element) { index, stage in
                if index > 0 { hairlineDivider }
                let completedAt = record.overhaulStageChecks.first { $0.stage == stage }?.completedAt
                HStack {
                    Image(systemName: completedAt == nil ? "circle" : "checkmark.circle.fill")
                        .foregroundStyle(
                            completedAt == nil ? DesignColorTokens.textSecondary : DesignColorTokens.accentCyan
                        )
                    Text(LocalizedStringKey(stage.localizationKey))
                        .font(DesignTypographyTokens.body)
                    Spacer()
                    if let completedAt {
                        Text(completedAt, format: .dateTime.year().month().day().hour().minute())
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                    }
                }
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.vertical, DesignSpacingTokens.sm)
            }
        }
    }

    /// 損傷内容カードです。
    private func damageCard(_ damage: MaintenanceDamageReport) -> some View {
        sectionCard(titleKey: "maintenance.damage.section.details") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                MacOSMaintenanceDamageDiagram(
                    selectedLocations: damage.locations,
                    markers: [],
                    onLocationTap: nil,
                    onMarkerTap: nil,
                    maxWidth: MacOSMaintenanceMetrics.overviewDiagramMaxWidth
                )
                if let kind = damage.kind {
                    labeledText(key: "maintenance.damage.section.kind", valueKey: kind.localizationKey)
                }
                labeledText(key: "maintenance.damage.section.status", valueKey: damage.status.localizationKey)
                if let cm = damage.sizeCentimeters {
                    labeledRaw(key: "maintenance.damage.field.size_cm", value: "\(cm.formatted()) cm")
                }
                if !damage.discoveredPlace.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    labeledRaw(key: "maintenance.damage.field.discovered_place", value: damage.discoveredPlace)
                }
            }
            .padding(DesignSpacingTokens.lg)
        }
    }

    /// 写真ギャラリーカードです。
    private var photosCard: some View {
        sectionCard(titleKey: "maintenance.section.photos", trailing: "\(record.photos.count)") {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 120), spacing: DesignSpacingTokens.md)],
                alignment: .leading,
                spacing: DesignSpacingTokens.md
            ) {
                ForEach(record.photos) { photo in
                    VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                        MacOSMaintenancePhotoThumbnail(data: photo.data, size: 112)
                        if !photo.caption.isEmpty {
                            Text(photo.caption)
                                .font(DesignTypographyTokens.caption)
                                .foregroundStyle(DesignColorTokens.textSecondary)
                                .lineLimit(2)
                        }
                    }
                }
            }
            .padding(DesignSpacingTokens.lg)
        }
    }

    /// 作業メモカードです。
    private var notesCard: some View {
        sectionCard(titleKey: "maintenance.field.notes") {
            Text(record.notes)
                .font(DesignTypographyTokens.body)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .textSelection(.enabled)
                .padding(DesignSpacingTokens.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// 見出し付き `DesignSurfaceStyle.contentCard` コンテナを生成します。
    private func sectionCard<Content: View>(
        titleKey: LocalizedStringKey,
        trailing: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text(titleKey)
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
            .padding(.horizontal, DesignSpacingTokens.xs)
            VStack(spacing: 0) { content() }
                .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// ローカライズキーの値を並べる補助行です。
    private func labeledText(key: LocalizedStringKey, valueKey: String) -> some View {
        HStack {
            Text(key).foregroundStyle(DesignColorTokens.textSecondary)
            Spacer()
            Text(LocalizedStringKey(valueKey)).foregroundStyle(DesignColorTokens.textPrimary)
        }
        .font(DesignTypographyTokens.subheadline)
    }

    /// 文字列の値を並べる補助行です。
    private func labeledRaw(key: LocalizedStringKey, value: String) -> some View {
        HStack {
            Text(key).foregroundStyle(DesignColorTokens.textSecondary)
            Spacer()
            Text(value).designNumericFont(DesignTypographyTokens.subheadline)
        }
        .font(DesignTypographyTokens.subheadline)
    }

    /// 1pt の水平区切り線です。
    private var hairlineDivider: some View {
        Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
    }
}
#endif
