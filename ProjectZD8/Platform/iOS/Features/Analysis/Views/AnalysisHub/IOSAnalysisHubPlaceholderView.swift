#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS 向けの全体解析ハブ画面（Phase 4 までの最小プレースホルダー）を描画します。
struct IOSAnalysisHubPlaceholderView: View {
    /// AppShell と共有している現在選択中の車両 ID です。
    @Binding var selectedVehicleID: VehicleID?

    /// 登録済み車両一覧です。
    let vehicles: [VehicleProfile]

    /// 上部設定歯車ボタン押下時に設定シートを開くクロージャです。
    let openSettings: () -> Void

    /// 選択中車両 ID に対応する車両プロフィールです。
    private var selectedVehicle: VehicleProfile? {
        guard let selectedVehicleID else { return nil }
        return vehicles.first(where: { $0.id == selectedVehicleID })
    }

    /// 選択中車両の表示と設定歯車ボタンを備えた最小プレースホルダーを描画します。
    ///
    /// 責務: Phase 2 のナビゲーション刷新配線先として、選択中車両 ID 表示と設定シート導線を提供します。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                headerCard
                vehicleSelectionCard
            }
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.top, DesignSpacingTokens.sm)
            .padding(.bottom, DesignSpacingTokens.xl)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationTitle("analysis.hub.title")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: openSettings) {
                    Image(systemName: "gearshape")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .tint(DesignColorTokens.accentCyan)
                .accessibilityLabel(Text("ios.navigation.settings"))
                .accessibilityIdentifier("ios-analysis-settings-button")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-analysis-hub")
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

    /// 選択中車両の名称・ID と切替メニューを表示するカードです。
    private var vehicleSelectionCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text("analysis.hub.placeholder.selected_vehicle")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                if vehicles.count > 1 {
                    vehicleSelectorMenu
                }
            }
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
                        .accessibilityIdentifier("ios-analysis-hub-vehicle-id")
                }
            } else if let selectedVehicleID {
                Text(selectedVehicleID.rawValue.uuidString)
                    .designNumericFont(DesignTypographyTokens.body.monospaced())
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .accessibilityIdentifier("ios-analysis-hub-vehicle-id")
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

    /// 登録車両が複数台ある場合に車両を切り替えられるメニューです。
    private var vehicleSelectorMenu: some View {
        Menu {
            ForEach(vehicles) { vehicle in
                Button {
                    selectedVehicleID = vehicle.id
                } label: {
                    if vehicle.id == selectedVehicleID {
                        Label(displayName(for: vehicle), systemImage: "checkmark")
                    } else {
                        Text(displayName(for: vehicle))
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("analysis.hub.placeholder.selected_vehicle"))
        .accessibilityIdentifier("ios-analysis-vehicle-picker")
    }

    /// 車両プロフィールの表示用名称を解決します。
    ///
    /// 責務: 車両名が空の場合は識別表示子または識別子文字列へフォールバックします。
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
