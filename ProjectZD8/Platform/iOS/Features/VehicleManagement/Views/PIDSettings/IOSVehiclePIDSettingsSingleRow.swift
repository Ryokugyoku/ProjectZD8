#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で重複候補を持たない単独 PID の収集 ON/OFF トグル行を描画します。
struct IOSVehiclePIDSettingsSingleRow: View {
    /// 表示対象の PID 選択項目です。
    let item: VehiclePIDSelectionItem
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 項目名・等幅 16 進識別子・収集状態・車種／高頻度／実験バッジ付きのトグル行を描画します。
    ///
    /// 責務: 単独 PID の収集有効切替とメタデータ（車種型式・`.high`・`.experimental`）を一目で判別可能にします。
    var body: some View {
        Toggle(isOn: Binding(
            get: { item.isEnabled },
            set: { send(.pidCollectionChanged(item.id, $0)) }
        )) {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                titleLine
                metadataLine
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("ios-pid-\(item.id.service)-\(item.id.pid)")
    }

    /// 項目名と実験的バッジの折り返し可能な行です。
    private var titleLine: some View {
        DesignFlowLayout(
            horizontalSpacing: DesignSpacingTokens.xs,
            verticalSpacing: DesignSpacingTokens.xs,
            alignment: .center
        ) {
            Text(item.nameKey.map { LocalizedStringKey($0) } ?? "garage.pid_settings.unconfirmed")
                .font(DesignTypographyTokens.body.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if item.verificationStatus == .experimental {
                DesignStatusCapsuleBadge(
                    titleKey: "garage.pid_settings.badge.experimental",
                    foregroundColor: DesignColorTokens.warningPeakOrange,
                    backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
                )
            }
        }
    }

    /// 16 進識別子・収集状態・高頻度タグ・車種専用バッジの折り返し可能な補助行です。
    private var metadataLine: some View {
        DesignFlowLayout(
            horizontalSpacing: DesignSpacingTokens.sm,
            verticalSpacing: DesignSpacingTokens.xs,
            alignment: .center
        ) {
            Text(VehiclePIDSelectionContent.servicePIDText(item.id))
                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.isEnabled ? "garage.pid_settings.collecting" : "garage.pid_settings.paused")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(
                    item.isEnabled
                        ? DesignColorTokens.connectedGreen
                        : DesignColorTokens.textSecondary
                )
                .fixedSize(horizontal: false, vertical: true)
            if item.pollingTier == .high {
                DesignStatusCapsuleBadge(
                    titleKey: "garage.pid_settings.badge.high_frequency",
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.separatorSubtle.opacity(0.5)
                )
            }
            if let modelCode = item.vehicleModelCode {
                VehicleModelBadge(modelCode: modelCode, size: 28)
            }
        }
    }
}
#endif
