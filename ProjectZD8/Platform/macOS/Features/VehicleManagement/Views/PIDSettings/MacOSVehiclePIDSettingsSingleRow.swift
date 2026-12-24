#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS で重複候補を持たない単独 PID の収集 ON/OFF トグル行を描画します。
struct MacOSVehiclePIDSettingsSingleRow: View {
    /// 表示対象の PID 選択項目です。
    let item: VehiclePIDSelectionItem
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 項目名・16 進識別子・車種バッジ・高頻度／実験バッジ・収集状態付きのトグル行を描画します。
    ///
    /// 責務: 単独 PID の収集有効切替と各種メタデータを macOS リスト行として整列表示します。
    var body: some View {
        Toggle(isOn: Binding(
            get: { item.isEnabled },
            set: { send(.pidCollectionChanged(item.id, $0)) }
        )) {
            HStack(spacing: DesignSpacingTokens.md) {
                Image(systemName: item.isEnabled ? "waveform.path.ecg" : "pause.circle")
                    .foregroundStyle(
                        item.isEnabled ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                    )
                    .frame(width: 24)
                titleAndIdentifier
                Spacer()
                trailingBadges
            }
            .padding(.vertical, DesignSpacingTokens.xs)
        }
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-pid-\(item.id.service)-\(item.id.pid)")
    }

    /// 名称・実験バッジ・等幅 16 進識別子の左側情報です。
    private var titleAndIdentifier: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(item.nameKey.map { LocalizedStringKey($0) } ?? "garage.pid_settings.unconfirmed")
                    .font(DesignTypographyTokens.body.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if item.verificationStatus == .experimental {
                    DesignStatusCapsuleBadge(
                        titleKey: "garage.pid_settings.badge.experimental",
                        foregroundColor: DesignColorTokens.warningPeakOrange,
                        backgroundColor: DesignColorTokens.warningPeakOrange.opacity(0.16)
                    )
                }
            }
            Text(VehiclePIDSelectionContent.servicePIDText(item.id))
                .designNumericFont(DesignTypographyTokens.caption.monospaced().weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 高頻度タグ・車種専用バッジ・収集状態テキストの右側群です。
    private var trailingBadges: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if item.pollingTier == .high {
                DesignStatusCapsuleBadge(
                    titleKey: "garage.pid_settings.badge.high_frequency",
                    foregroundColor: DesignColorTokens.textSecondary,
                    backgroundColor: DesignColorTokens.separatorSubtle.opacity(0.5)
                )
            }
            if let modelCode = item.vehicleModelCode {
                VehicleModelBadge(modelCode: modelCode)
                    .scaleEffect(0.78)
                    .frame(width: 30, height: 30)
            }
            Text(item.isEnabled ? "garage.pid_settings.collecting" : "garage.pid_settings.paused")
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(
                    item.isEnabled ? DesignColorTokens.connectedGreen : DesignColorTokens.textSecondary
                )
        }
    }
}
#endif
