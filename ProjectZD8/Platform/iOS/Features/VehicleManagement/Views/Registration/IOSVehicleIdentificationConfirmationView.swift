#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で OBD 識別結果の全観測項目を確認し、車両登録または未登録接続・取消を選択します。
struct IOSVehicleIdentificationConfirmationView: View {
    /// 確認対象の OBD 識別観測です。
    let snapshot: VehicleIdentificationSnapshot
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 観測識別子、全取得フィールド一覧、登録／未登録接続／取消操作を描画します。
    ///
    /// 責務: 未取得値を推測せず取得済み項目を明確に提示し、次の接続方針を選択できるようにします。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                summaryCard
                if !snapshot.fields.isEmpty {
                    fieldsCard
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

    /// 登録確定・未登録接続・取消の操作ボタン群です。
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

            HStack(spacing: DesignSpacingTokens.md) {
                Button {
                    send(.unregisteredConnectionConfirmed)
                } label: {
                    Text("garage.identification.connect_without_registering")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("ios-vehicle-connect-without-registering")

                Button(role: .cancel) {
                    send(.registrationCancelled)
                } label: {
                    Text("garage.cancel")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            }
        }
    }
}
#endif
