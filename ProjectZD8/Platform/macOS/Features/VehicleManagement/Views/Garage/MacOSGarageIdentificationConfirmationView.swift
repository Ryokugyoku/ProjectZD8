#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で未登録車両の OBD 識別確認画面を表示します。
struct MacOSGarageIdentificationConfirmationView: View {
    /// 確認対象の OBD 識別観測です。
    let snapshot: VehicleIdentificationSnapshot
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 観測識別子、取得済み全項目、登録／未登録接続／取消操作を表示します。
    ///
    /// 責務: 未取得値を推測せず取得項目を明確に表示し、登録要否を選択できるようにします。
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xl) {
                headerCard
                if !snapshot.fields.isEmpty {
                    fieldsCard
                }
                actionsBar
            }
            .padding(DesignSpacingTokens.xl)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
        .background(DesignColorTokens.backgroundGrouped)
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
            Button("garage.identification.connect_without_registering") {
                send(.unregisteredConnectionConfirmed)
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("macos-garage-connect-without-registering")
            Spacer()
            Button("garage.identification.confirm") {
                send(.identificationConfirmed)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("macos-garage-identification-confirm")
        }
    }
}
#endif
