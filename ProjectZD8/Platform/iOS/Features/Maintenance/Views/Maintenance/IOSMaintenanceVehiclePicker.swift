#if os(iOS)
import SwiftUI
import ZD8Domain

/// 整備の対象車両選択と、選択車両の記録件数・交換期限・未修理傷のサマリーを表示します。
struct IOSMaintenanceVehiclePicker: View {
    /// 選べる登録車両です。
    let vehicles: [VehicleProfile]
    /// 選択中の車両 ID です。
    let selectedVehicleID: VehicleID?
    /// 対象車両の集計サマリーです。
    let summary: MaintenancePresentationContent.SummaryMetrics
    /// 車両を選んだ時の処理です。
    let onSelect: (VehicleID) -> Void

    /// 車両セレクタとコンパクトなサマリー指標を `contentCard` 内に描画します。
    ///
    /// 責務: 車両切替と車両ごとの全体状況の把握を1枚のカードへまとめます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            if vehicles.isEmpty {
                Label("maintenance.vehicle.empty", systemImage: "car.badge.questionmark")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Image(systemName: "car.side.fill")
                        .foregroundStyle(DesignColorTokens.accentCyan)
                    Text("maintenance.vehicle")
                        .font(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: DesignSpacingTokens.xs)
                    Picker("maintenance.vehicle", selection: selection) {
                        ForEach(vehicles) { vehicle in
                            Text(MaintenancePresentationContent.displayVehicleName(for: vehicle) ?? "")
                                .tag(vehicle.id)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(DesignColorTokens.textPrimary)
                }
                summaryRow
            }
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 記録件数・要注意期限数・未修理傷数を横並びに示すサマリー行です。
    private var summaryRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            summaryItem(
                titleKey: "maintenance.summary.records",
                value: "\(summary.recordCount)",
                accent: DesignColorTokens.accentCyan
            )
            divider
            summaryItem(
                titleKey: "maintenance.summary.due_attention",
                value: "\(summary.attentionDueCount)",
                accent: summary.overdueCount > 0 ? DesignColorTokens.destructiveRed : DesignColorTokens.warningPeakOrange
            )
            divider
            summaryItem(
                titleKey: "maintenance.summary.unrepaired_damage",
                value: "\(summary.unrepairedDamageCount)",
                accent: summary.unrepairedDamageCount > 0 ? DesignColorTokens.destructiveRed : DesignColorTokens.textSecondary
            )
        }
    }

    /// サマリー1項目を描画します。
    private func summaryItem(titleKey: LocalizedStringKey, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(titleKey)
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
            Text(value)
                .designNumericFont(DesignTypographyTokens.cardTitle)
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 項目間の縦区切り線です。
    private var divider: some View {
        Rectangle()
            .fill(DesignColorTokens.separatorSubtle)
            .frame(width: 1, height: 28)
    }

    /// 選択中の車両を型付き操作へ変換する Binding です。
    private var selection: Binding<VehicleID> {
        Binding(
            get: { selectedVehicleID ?? vehicles.first?.id ?? VehicleID() },
            set: onSelect
        )
    }
}
#endif
