#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone 全体解析ハブの車両ヘッダー・エンジン型式チップ・車両切替メニューを表示するカードです。
struct IOSAnalysisHubHeaderCard: View {
    /// ハブの構築済み表示モデルです。
    let presentation: AnalysisHubPresentation
    /// AppShell と共有する選択中車両 ID です。
    @Binding var selectedVehicleID: VehicleID?
    /// 登録済み車両一覧です。
    let vehicles: [VehicleProfile]
    /// ワークスペース操作の送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 切替メニューに表示する車両選択肢一覧です。
    private var pickerVehicles: [AnalysisHubPresentation.VehicleOption] {
        if !vehicles.isEmpty {
            return vehicles.filter { $0.deletedAt == nil }.map { vehicle in
                AnalysisHubPresentation.VehicleOption(
                    id: vehicle.id,
                    name: displayName(for: vehicle),
                    engineModel: vehicle.engineModel.isEmpty ? nil : vehicle.engineModel,
                    isSelected: vehicle.id == activeVehicleID
                )
            }
        }
        return presentation.vehicleOptions
    }

    /// 選択中車両 ID（バインディング優先）です。
    private var activeVehicleID: VehicleID? {
        selectedVehicleID ?? presentation.selectedVehicleID
    }

    /// 現在選択中の車両名です。
    private var resolvedVehicleName: String {
        let trimmed = presentation.vehicleName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        if let activeVehicleID,
           let matched = pickerVehicles.first(where: { $0.id == activeVehicleID }) {
            return matched.name
        }
        return ""
    }

    /// 車両見出し・未入力時非表示のエンジン型式チップ・車両 ID・車両ピッカーを描画します。
    ///
    /// 責務: 車両情報と複数台時の切替導線・UI テスト識別子を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            topRow
            if let activeVehicleID {
                vehicleIDRow(activeVehicleID)
            }
            if presentation.isRefreshing {
                refreshingRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
    }

    /// 車両アイコン・名称・エンジン型式チップ・複数台ピッカーの上段行です。
    private var topRow: some View {
        HStack(alignment: .center, spacing: IOSAnalysisMetrics.cardSpacing) {
            Image(systemName: "car.fill")
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                if !resolvedVehicleName.isEmpty {
                    Text(verbatim: resolvedVehicleName)
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(2)
                } else {
                    Text("analysis.hub.empty.no_vehicle")
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                if let engineModel = presentation.engineModelDisplay {
                    engineModelChip(engineModel)
                }
            }
            Spacer(minLength: 0)
            if pickerVehicles.count > 1 {
                vehicleSelectorMenu
            }
        }
    }

    /// 入力済みエンジン型式を示すチップです（未入力時は描画しません）。
    ///
    /// 責務: エンジン型式が入力済みの場合のみ識別チップを表示します。
    private func engineModelChip(_ engineModel: String) -> some View {
        Text(verbatim: engineModel)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, 2)
            .background(
                DesignColorTokens.accentCyan.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity),
                in: Capsule()
            )
    }

    /// 選択中車両の UUID を表示する補助行です。
    ///
    /// 責務: 既存 UI テスト契約の `ios-analysis-hub-vehicle-id` を維持表示します。
    private func vehicleIDRow(_ vehicleID: VehicleID) -> some View {
        Text(verbatim: vehicleID.rawValue.uuidString)
            .designNumericFont(DesignTypographyTokens.caption.monospaced())
            .foregroundStyle(DesignColorTokens.textTertiary)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityIdentifier("ios-analysis-hub-vehicle-id")
    }

    /// バックグラウンド再集計中のインジケータ行です。
    private var refreshingRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            ProgressView()
                .controlSize(.small)
                .tint(DesignColorTokens.accentCyan)
            Text("analysis.hub.refreshing")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 登録車両が複数台ある場合に車両を切り替えられるメニューです。
    private var vehicleSelectorMenu: some View {
        Menu {
            ForEach(pickerVehicles) { vehicle in
                Button {
                    selectedVehicleID = vehicle.id
                    if presentation.selectedVehicleID != vehicle.id {
                        send(.vehicleSelected(vehicle.id))
                    }
                } label: {
                    if vehicle.id == activeVehicleID {
                        Label(vehicle.name, systemImage: "checkmark")
                    } else {
                        Text(vehicle.name)
                    }
                }
            }
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.accentCyan)
                .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(Text("analysis.hub.vehicle_picker.label"))
        .accessibilityIdentifier("ios-analysis-vehicle-picker")
    }

    /// 車両プロフィールの表示名称を解決します。
    ///
    /// 責務: 車両名が空の場合は匿名 UUID 文字列へフォールバックします（VIN / OBD 識別子は表示しません）。
    private func displayName(for vehicle: VehicleProfile) -> String {
        let trimmed = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? vehicle.id.rawValue.uuidString : trimmed
    }
}
#endif
