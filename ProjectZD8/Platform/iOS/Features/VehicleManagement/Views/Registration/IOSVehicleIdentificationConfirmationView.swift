#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で OBD 識別結果の全観測項目を確認し、既存未紐づけ車両へのマージ・新規登録・未登録接続・取消を選択します。
struct IOSVehicleIdentificationConfirmationView: View {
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

    /// 観測識別子、全取得フィールド一覧、既存車両マージ候補、登録／未登録接続操作を描画します。
    ///
    /// 責務: 未取得値を推測せず取得済み項目を明確に提示し、重複キャンセルを排した単一導線で次の接続方針を選択できるようにします。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                if let failureKey {
                    failureBannerCard(key: failureKey)
                }
                summaryCard
                if !snapshot.fields.isEmpty {
                    fieldsCard
                }
                if !unlinkedCandidates.isEmpty {
                    IOSExistingVehicleMergeSection(
                        candidates: unlinkedCandidates,
                        isPersistenceBusy: isPersistenceBusy
                    ) { vehicle in
                        send(.linkPendingIdentificationToExistingVehicle(vehicle.id))
                    }
                }
                actionsSection
                Text("garage.identification.description")
                    .font(DesignTypographyTokens.footnote)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .padding(.horizontal, DesignSpacingTokens.margin)
            .padding(.vertical, DesignSpacingTokens.lg)
        }
        .background(DesignColorTokens.backgroundGrouped.ignoresSafeArea())
        .navigationBarBackButtonHidden(true)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("garage.cancel", role: .cancel) {
                    send(.registrationCancelled)
                }
                .disabled(isPersistenceBusy)
                .accessibilityIdentifier("ios-vehicle-identification-cancel")
            }
        }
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
            .accessibilityIdentifier("ios-vehicle-identification-error")
    }

    /// 検出された VIN または非 VIN 識別子を強調表示する先頭カードです。
    private var summaryCard: some View {
        let labelKey = snapshot.vin == nil ? "garage.field.obd_identifier" : "garage.identification.vin"
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Label("garage.identification.eyebrow", systemImage: "car.badge.gearshape")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.accentCyan)
            Text("garage.identification.title")
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(LocalizedStringKey(labelKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Text(snapshot.vin ?? snapshot.obdIdentifier ?? "—")
                .designNumericFont(DesignTypographyTokens.sectionTitle.monospaced())
                .foregroundStyle(DesignColorTokens.textPrimary)
                .textSelection(.enabled)
        }
        .padding(DesignSpacingTokens.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// ECU から取得できたすべての観測項目を 1pt 区切り線付きで並べます。
    private var fieldsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(snapshot.fields.enumerated()), id: \.element.id) { index, field in
                if index > 0 {
                    Rectangle()
                        .fill(DesignColorTokens.separator)
                        .frame(height: 1)
                }
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(field.label)
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text(field.value)
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .textSelection(.enabled)
                    Text(field.source)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .padding(DesignSpacingTokens.lg)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
    }

    /// 登録確定・未登録接続の操作ボタン群です（キャンセルはナビゲーションバーへ単一化）。
    private var actionsSection: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            Button {
                send(.identificationConfirmed)
            } label: {
                Text("garage.identification.confirm")
                    .font(DesignTypographyTokens.cardTitle)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .controlSize(.large)
            .disabled(isPersistenceBusy)

            Button {
                send(.unregisteredConnectionConfirmed)
            } label: {
                Text("garage.identification.connect_without_registering")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(isPersistenceBusy)
            .accessibilityIdentifier("ios-vehicle-connect-without-registering")
        }
    }
}
#endif
