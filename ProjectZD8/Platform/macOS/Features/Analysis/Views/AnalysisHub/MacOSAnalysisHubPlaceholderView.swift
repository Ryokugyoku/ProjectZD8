#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 向けの全体解析ハブ画面（Phase 4 までの最小プレースホルダー）を描画します。
struct MacOSAnalysisHubPlaceholderView: View {
    /// AppShell サイドバーと共有している現在選択中の車両 ID です。
    let selectedVehicleID: VehicleID?

    /// 登録済み車両一覧です。
    let vehicles: [VehicleProfile]

    /// 選択中車両 ID に対応する車両プロフィールです。
    private var selectedVehicle: VehicleProfile? {
        guard let selectedVehicleID else { return nil }
        return vehicles.first(where: { $0.id == selectedVehicleID })
    }

    /// 選択中車両の識別情報とハブ準備状態の最小プレースホルダーを描画します。
    ///
    /// 責務: Phase 2 のナビゲーション刷新配線先として、選択中車両 ID と名称を一貫表示します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                headerCard
                vehicleSelectionCard
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
        .navigationTitle("analysis.hub.title")
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub")
    }

    /// 画面タイトルと準備案内を示すカードです。
    private var headerCard: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: "chart.xyaxis.line")
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                Text("analysis.hub.title")
                    .font(DesignTypographyTokens.sectionTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("analysis.hub.placeholder.subtitle")
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 選択中の車両名称と車両 ID を表示するカードです。
    private var vehicleSelectionCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("analysis.hub.placeholder.selected_vehicle")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            if let selectedVehicle {
                Text(displayName(for: selectedVehicle))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text("analysis.hub.placeholder.vehicle_id")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(selectedVehicle.id.rawValue.uuidString)
                        .designNumericFont(DesignTypographyTokens.caption.monospaced())
                        .foregroundStyle(DesignColorTokens.textTertiary)
                        .accessibilityIdentifier("macos-analysis-hub-vehicle-id")
                }
            } else if let selectedVehicleID {
                Text(selectedVehicleID.rawValue.uuidString)
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .accessibilityIdentifier("macos-analysis-hub-vehicle-id")
            } else {
                Text("analysis.hub.placeholder.no_vehicle")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(DesignSpacingTokens.lg)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 車両プロフィールの表示用名称を解決します。
    ///
    /// 責務: 車両名が空の場合は識別表示子または既定ラベルへフォールバックします。
    /// - Parameter vehicle: 表示対象の車両プロフィール。
    /// - Returns: 空でない車両名称文字列。
    private func displayName(for vehicle: VehicleProfile) -> String {
        let trimmedName = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty { return trimmedName }
        let trimmedIdentifier = vehicle.displayIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedIdentifier.isEmpty ? vehicle.id.rawValue.uuidString : trimmedIdentifier
    }
}
#endif
