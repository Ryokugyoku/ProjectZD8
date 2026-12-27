#if os(iOS)
import SwiftUI
import ZD8Domain

/// 車両を特定できなかったログを選び、登録済みの車両へ紐付ける iOS の画面です。
struct IOSVehicleUnknownSessionAssignmentView: View {
    /// 紐付け画面の状態です。
    let state: VehicleUnknownSessionAssignmentState
    /// 候補の登録済み車両です。
    let vehicles: [VehicleProfile]
    /// 操作を通知するクロージャです。
    let send: (VehicleUnknownSessionAction) -> Void

    /// ログの一覧・車両の一覧・失敗の表示と、閉じる・紐付けの操作を提供します。
    ///
    /// 責務: `.insetGrouped` リストへ部品を配置し、選択・紐付け・閉じる操作を型付き操作として通知します。
    var body: some View {
        NavigationStack {
            List {
                if let failureKey = state.failureKey {
                    Section {
                        Label {
                            Text(LocalizedStringKey(failureKey))
                                .font(DesignTypographyTokens.footnote.weight(.medium))
                                .foregroundStyle(DesignColorTokens.textPrimary)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                        }
                    }
                }
                sessionsSection
                vehiclesSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
            .navigationTitle(Text("vehicle_unknown.assignment.title"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("vehicle_unknown.assignment.close") { send(.assignmentDismissed) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("vehicle_unknown.assignment.assign") { send(.assignRequested(vehicles: vehicles)) }
                        .disabled(!state.canAssign(among: vehicles))
                        .tint(DesignColorTokens.accentCyan)
                }
            }
        }
        .accessibilityIdentifier("ios-vehicle-unknown-session-assignment")
    }

    /// 紐付けるログを選ぶ区画です。
    private var sessionsSection: some View {
        Section("vehicle_unknown.assignment.sessions.header") {
            ForEach(state.sessions) { session in
                IOSVehicleUnknownSessionAssignmentSessionRow(
                    session: session,
                    isSelected: state.isSelected(session.id),
                    toggle: { send(.sessionSelectionToggled(session.id)) }
                )
            }
        }
    }

    /// 紐付け先の車両を選ぶ区画です。
    private var vehiclesSection: some View {
        Section("vehicle_unknown.assignment.vehicles.header") {
            if let messageKey = state.noVehicleMessageKey(among: vehicles) {
                Text(LocalizedStringKey(messageKey))
                    .font(DesignTypographyTokens.subheadline)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            if let registerTitleKey = state.registerVehicleButtonTitleKey(among: vehicles) {
                registerVehicleButton(titleKey: registerTitleKey)
            }
            ForEach(vehicles) { vehicle in
                IOSVehicleUnknownSessionAssignmentVehicleRow(
                    vehicle: vehicle,
                    isSelected: state.selectedVehicleID == vehicle.id,
                    select: { send(.vehicleSelected(vehicle.id)) }
                )
            }
        }
    }

    /// 登録済み車両が無い時に新規車両登録へ進む操作ボタンです。
    ///
    /// 責務: シアン強調の主操作ボタンを描画し、タップ時に新規車両登録要求を通知します。
    /// - Parameter titleKey: ボタンに表示するローカライズキー。
    /// - Returns: 新規車両登録へ遷移するボタン。
    private func registerVehicleButton(titleKey: String) -> some View {
        Button {
            send(.registerVehicleRequested)
        } label: {
            Label(LocalizedStringKey(titleKey), systemImage: "plus.circle.fill")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: IOSVehicleUnknownSessionMetrics.actionMinHeight)
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("ios-vehicle-unknown-session-assignment-register-vehicle")
    }
}
#endif
