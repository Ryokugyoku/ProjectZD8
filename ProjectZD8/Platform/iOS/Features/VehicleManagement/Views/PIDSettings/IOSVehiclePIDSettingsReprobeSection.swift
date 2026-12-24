#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の PID 設定シート内で非記録中限定の手動再探索ボタンとインライン結果バナーを描画します。
struct IOSVehiclePIDSettingsReprobeSection: View {
    /// 再探索対象の車両識別子です。
    let vehicleID: VehicleID?
    /// 現在接続または走行記録が進行中かどうかです。
    let isConnectionActive: Bool
    /// 手動再探索が現在進行中かどうかです。
    let isReprobingPIDs: Bool
    /// 再探索失敗時のシート内インラインバナーキーです。
    let pidReprobeErrorKey: String?
    /// 再探索完了時のシート内インラインバナーキーです。
    let pidReprobeNoticeKey: String?
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// 再探索アクションボタン、記録中停止案内、シート内エラー／完了バナーを描画します。
    ///
    /// 責務: 記録中は操作を抑止して案内を出し、実行結果とエラーはすべてシート内インラインに留めます。
    var body: some View {
        let canReprobe = VehiclePIDSettingsPresentation.canTriggerReprobe(
            vehicleID: vehicleID,
            isConnectionActive: isConnectionActive,
            isReprobingPIDs: isReprobingPIDs
        )
        let banner = VehiclePIDSettingsPresentation.inlineStatusBanner(
            errorKey: pidReprobeErrorKey,
            noticeKey: pidReprobeNoticeKey
        )

        Section {
            reprobeButton(isEnabled: canReprobe)
            if isConnectionActive {
                recordingActiveNote
            }
            if let banner {
                inlineBannerRow(for: banner)
            }
        }
    }

    /// 対応 PID 再探索を実行するシアンボタンです。
    ///
    /// 責務: 再探索進行中は `ProgressView` を示し、非記録中かつ対象車両ありの場合のみ押下可能にします。
    private func reprobeButton(isEnabled: Bool) -> some View {
        Button {
            guard let vehicleID else { return }
            send(.reprobeVehiclePIDs(vehicleID: vehicleID, isConnectionActive: isConnectionActive))
        } label: {
            HStack(spacing: DesignSpacingTokens.sm) {
                if isReprobingPIDs {
                    ProgressView()
                        .controlSize(.small)
                        .tint(DesignColorTokens.accentCyan)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                Text(isReprobingPIDs ? "garage.pid_settings.reprobe.in_progress" : "garage.pid_settings.reprobe.button")
                    .font(DesignTypographyTokens.body.weight(.semibold))
            }
            .foregroundStyle(isEnabled ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .disabled(!isEnabled)
        .accessibilityIdentifier("ios-pid-reprobe-button")
    }

    /// 接続・記録中により再探索が無効化されていることを示す案内行です。
    private var recordingActiveNote: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "record.circle")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text("garage.pid_settings.reprobe.recording_disabled_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("ios-pid-reprobe-recording-note")
    }

    /// エラーまたは完了通知をシート内インラインバナーとして描画します。
    ///
    /// 責務: Home タブを乗っ取らずに再探索の失敗・完了理由をシート内へ直接提示します。
    @ViewBuilder
    private func inlineBannerRow(for banner: VehiclePIDSettingsPresentation.ReprobeBanner) -> some View {
        switch banner {
        case let .error(key):
            inlineBannerContent(
                key: key,
                systemImage: "exclamationmark.triangle.fill",
                tint: DesignColorTokens.destructiveRed
            )
            .accessibilityIdentifier("ios-pid-reprobe-error-banner")
        case let .notice(key):
            inlineBannerContent(
                key: key,
                systemImage: "checkmark.circle.fill",
                tint: DesignColorTokens.connectedGreen
            )
            .accessibilityIdentifier("ios-pid-reprobe-notice-banner")
        }
    }

    /// 配色の統一されたインライン通知バナーの共通レイアウトです。
    ///
    /// 責務: シンボル・ローカライズ文言・角丸背景を一貫した余白で描画します。
    private func inlineBannerContent(
        key: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.sm)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(DesignSpacingTokens.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
    }
}
#endif
