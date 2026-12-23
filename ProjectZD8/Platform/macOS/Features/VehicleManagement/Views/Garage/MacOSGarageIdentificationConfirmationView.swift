#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で未登録車両の OBD 識別確認画面を表示します。
struct MacOSGarageIdentificationConfirmationView: View {
    /// 確認対象の OBD 識別観測です。
    let snapshot: VehicleIdentificationSnapshot
    /// マージ候補となる OBD 未紐づけ既存車両一覧です。
    var unlinkedCandidates: [VehicleProfile] = []
    /// 永続化・マージ処理の実行中フラグです。
    var isPersistenceBusy: Bool = false
    /// マージ失敗などのインラインエラーキーです。
    var failureKey: String? = nil
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 観測識別子、取得済み全項目、既存車両マージ候補、登録／未登録接続／取消操作を表示します。
    ///
    /// 責務: 未取得値を推測せず取得項目を明確に表示し、既存車両への紐づけや登録要否を選択できるようにします。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                if let failureKey {
                    failureBannerCard(key: failureKey)
                }
                headerCard
                if !snapshot.fields.isEmpty {
                    fieldsCard
                }
                if !unlinkedCandidates.isEmpty {
                    MacOSExistingVehicleMergeSection(
                        candidates: unlinkedCandidates,
                        isPersistenceBusy: isPersistenceBusy
                    ) { vehicle in
                        send(.linkPendingIdentificationToExistingVehicle(vehicle.id))
                    }
                }
                actionsBar
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
    }

    /// 紐づけ失敗などのエラーをシステムレッドで表示するインラインバナーです。
    ///
    /// 責務: 画面を閉じずにエラー原因を再試行可能な状態で通知します。
    /// - Parameter key: エラー文言のローカライズキー。
    /// - Returns: エラーバナーカード。
    private func failureBannerCard(key: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return Label(LocalizedStringKey(key), systemImage: "exclamationmark.triangle.fill")
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.destructiveRed)
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
            .overlay {
                shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
            }
            .accessibilityIdentifier("macos-garage-identification-error")
    }

    /// 検出された VIN / OBD 識別子と案内文言をまとめる先頭カードです。
    private var headerCard: some View {
        let labelKey = snapshot.vin == nil ? "garage.field.obd_identifier" : "garage.identification.vin"
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Label("garage.identification.eyebrow", systemImage: "car.badge.gearshape")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text("garage.identification.title")
                .font(DesignTypographyTokens.displayTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("garage.identification.description")
                .font(DesignTypographyTokens.subheadline)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Divider()
            Text(LocalizedStringKey(labelKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(snapshot.vin ?? snapshot.obdIdentifier ?? "—")
                .designNumericFont(DesignTypographyTokens.screenTitle.monospaced())
                .foregroundStyle(DesignColorTokens.textPrimary)
                .textSelection(.enabled)
        }
        .padding(DesignSpacingTokens.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 取得済み全観測フィールドを表示するテーブルカードです。
    private var fieldsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(snapshot.fields.enumerated()), id: \.element.id) { index, field in
                if index > 0 {
                    Rectangle()
                        .fill(DesignColorTokens.separator)
                        .frame(height: 1)
                }
                HStack(alignment: .firstTextBaseline, spacing: DesignSpacingTokens.lg) {
                    Text(field.label)
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .frame(width: 180, alignment: .leading)
                    Text(field.value)
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .textSelection(.enabled)
                    Spacer(minLength: DesignSpacingTokens.md)
                    Text(field.source)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                .padding(.horizontal, DesignSpacingTokens.lg)
                .padding(.vertical, DesignSpacingTokens.md)
            }
        }
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 取消・未登録接続・登録確定の操作ボタン行です。
    private var actionsBar: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Button("garage.cancel", role: .cancel) {
                send(.registrationCancelled)
            }
            .buttonStyle(.bordered)
            .disabled(isPersistenceBusy)
            Button("garage.identification.connect_without_registering") {
                send(.unregisteredConnectionConfirmed)
            }
            .buttonStyle(.bordered)
            .disabled(isPersistenceBusy)
            .accessibilityIdentifier("macos-garage-connect-without-registering")
            Spacer()
            Button("garage.identification.confirm") {
                send(.identificationConfirmed)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .keyboardShortcut(.defaultAction)
            .disabled(isPersistenceBusy)
            .accessibilityIdentifier("macos-garage-identification-confirm")
        }
    }
}
#endif
