#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の PID 設定シート上部にタイトル・負荷実数バー・再探索操作・実験表示トグル・インライン通知を描画します。
struct MacOSVehiclePIDSettingsHeaderBar: View {
    /// 上部へ表示するポーリング負荷の実数インジケータです。
    let loadIndicator: VehiclePIDPollingLoadIndicator
    /// 全対応 PID 件数です。
    let totalItemCount: Int
    /// 設定対象の車両 ID です。
    let vehicleID: VehicleID?
    /// 現在接続または走行記録が進行中かどうかです。
    let isConnectionActive: Bool
    /// 手動 PID 再探索の実行中フラグです。
    let isReprobingPIDs: Bool
    /// 再探索失敗時のシート内インラインバナーキーです。
    let pidReprobeErrorKey: String?
    /// 再探索完了時のシート内インラインバナーキーです。
    let pidReprobeNoticeKey: String?
    /// 収集状態フィルタのバインディングです。
    @Binding var filter: VehiclePIDSelectionContent.FilterOption
    /// 実験的／検証 PID を一覧へ表示するかどうかです。
    let showsExperimentalPIDs: Bool
    /// 対象車両で実験的 PID を裏側で収集するかどうかです。
    let collectsExperimentalPIDs: Bool
    /// 収集モード保存処理の実行中フラグです。
    let isSavingCollectionMode: Bool
    /// 収集モード保存失敗時のシート内インラインエラーキーです。
    let collectionModeErrorKey: String?
    /// 実験的／検証 PID の表示設定変更を通知します。
    let changeShowsExperimentalPIDs: (Bool) -> Void
    /// 収集モード（通常走行／探索・収集）の切替を通知します。
    let onExperimentalCollectionChanged: (Bool) -> Void
    /// 車両管理操作の通知先です。
    let send: (VehicleManagementAction) -> Void

    /// ヘッダー操作群、負荷サマリー、収集モード切替、実験トグル、インラインステータスバナーを提供します。
    ///
    /// 責務: 負荷実数・高負荷警告・再探索操作・収集モード・実験 PID トグルをシート上部に整理し、Home 画面へのエラー流出を防ぎます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            topActionRow
            loadSummaryBar
            collectionModeRow
            controlsRow
            if loadIndicator.isElevatedLoad {
                elevatedLoadNotice
            }
            if isConnectionActive {
                recordingActiveNotice
            }
            if let banner = VehiclePIDSettingsPresentation.inlineStatusBanner(
                errorKey: pidReprobeErrorKey,
                noticeKey: pidReprobeNoticeKey
            ) {
                inlineBannerView(for: banner)
            }
            if let collectionModeErrorKey {
                bannerContainer(
                    key: collectionModeErrorKey,
                    systemImage: "exclamationmark.triangle.fill",
                    tint: DesignColorTokens.destructiveRed
                )
                .accessibilityIdentifier("macos-pid-collection-mode-error-banner")
            }
        }
        .padding(DesignSpacingTokens.lg)
    }

    /// タイトル・件数概要・フィルタ・再探索ボタン・閉じるボタンを配置した最上段です。
    private var topActionRow: some View {
        HStack(spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text("garage.pid_settings.title")
                    .font(DesignTypographyTokens.screenTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("garage.pid_settings.summary \(loadIndicator.totalEnabledCount) \(totalItemCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: DesignSpacingTokens.md)
            Picker("garage.pid_settings.filter", selection: $filter) {
                ForEach(VehiclePIDSelectionContent.FilterOption.allCases) { option in
                    Text(LocalizedStringKey(option.titleKey)).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)
            .accessibilityIdentifier("macos-pid-filter-picker")

            reprobeButton
            Button("common.close") {
                send(.pidSettingsClosed)
            }
            .buttonStyle(.bordered)
        }
    }

    /// 非記録中限定の「対応 PID を再探索」シアンボタンです。
    private var reprobeButton: some View {
        let canReprobe = VehiclePIDSettingsPresentation.canTriggerReprobe(
            vehicleID: vehicleID,
            isConnectionActive: isConnectionActive,
            isReprobingPIDs: isReprobingPIDs
        )
        return Button {
            guard let vehicleID else { return }
            send(.reprobeVehiclePIDs(vehicleID: vehicleID, isConnectionActive: isConnectionActive))
        } label: {
            HStack(spacing: DesignSpacingTokens.xs) {
                if isReprobingPIDs {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                Text(isReprobingPIDs ? "garage.pid_settings.reprobe.in_progress" : "garage.pid_settings.reprobe.button")
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .disabled(!canReprobe)
        .accessibilityIdentifier("macos-pid-reprobe-button")
    }

    /// 実数のみで負荷内訳を表示するサマリーバーです。
    private var loadSummaryBar: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            loadMetricPill(
                key: "garage.pid_settings.load.total \(loadIndicator.totalEnabledCount)",
                tint: DesignColorTokens.accentCyan
            )
            loadMetricPill(
                key: "garage.pid_settings.load.high_frequency \(loadIndicator.highFrequencyEnabledCount)",
                tint: loadIndicator.isElevatedLoad
                    ? DesignColorTokens.warningPeakOrange
                    : DesignColorTokens.textSecondary
            )
            loadMetricPill(
                key: "garage.pid_settings.load.background_experimental \(loadIndicator.backgroundExperimentalEnabledCount)",
                tint: DesignColorTokens.textSecondary
            )
            Spacer(minLength: 0)
        }
        .accessibilityIdentifier("macos-pid-load-indicator")
    }

    /// 実数指標を表示する等幅数字ピルです。
    ///
    /// 責務: 1 指標の現在件数をカプセルと等幅数字で視認性よく表示します。
    private func loadMetricPill(key: LocalizedStringKey, tint: Color) -> some View {
        Text(key)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(tint.opacity(0.12), in: Capsule(style: DesignRadiusTokens.cornerStyle))
    }

    /// 通常走行モードと探索・収集モードを切り替えるセグメント設定行です。
    private var collectionModeRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.md) {
                Text("garage.pid_settings.collection_mode.title")
                    .font(DesignTypographyTokens.subheadline.weight(.medium))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: DesignSpacingTokens.md)
                if isSavingCollectionMode {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityIdentifier("macos-pid-collection-mode-saving")
                }
                Picker(
                    "garage.pid_settings.collection_mode.title",
                    selection: Binding(
                        get: { collectsExperimentalPIDs },
                        set: { onExperimentalCollectionChanged($0) }
                    )
                ) {
                    Text("garage.pid_settings.collection_mode.normal").tag(false)
                    Text("garage.pid_settings.collection_mode.explore").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .tint(DesignColorTokens.accentCyan)
                .disabled(vehicleID == nil || isSavingCollectionMode)
                .accessibilityIdentifier("macos-pid-collection-mode-picker")
            }
            Text("garage.pid_settings.collection_mode.description")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 実験的 PID 表示トグルと次回接続時反映の注記行です。
    private var controlsRow: some View {
        HStack(alignment: .top, spacing: DesignSpacingTokens.lg) {
            Toggle(
                isOn: Binding(
                    get: { showsExperimentalPIDs },
                    set: { changeShowsExperimentalPIDs($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("garage.pid_settings.experimental_toggle.title")
                        .font(DesignTypographyTokens.subheadline.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("garage.pid_settings.experimental_toggle.note")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .toggleStyle(.switch)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-pid-experimental-toggle")

            Spacer(minLength: DesignSpacingTokens.md)

            Text("garage.pid_settings.next_connection_note")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .multilineTextAlignment(.trailing)
        }
    }

    /// 高負荷目安超過時のみ表示するオレンジ注意バナーです。
    private var elevatedLoadNotice: some View {
        bannerContainer(
            key: "garage.pid_settings.load.elevated_warning",
            systemImage: "exclamationmark.triangle.fill",
            tint: DesignColorTokens.warningPeakOrange
        )
        .accessibilityIdentifier("macos-pid-load-elevated-warning")
    }

    /// 接続・記録中により再探索が無効化されている旨の案内バナーです。
    private var recordingActiveNotice: some View {
        bannerContainer(
            key: "garage.pid_settings.reprobe.recording_disabled_note",
            systemImage: "record.circle",
            tint: DesignColorTokens.warningPeakOrange
        )
        .accessibilityIdentifier("macos-pid-reprobe-recording-note")
    }

    /// シート内インラインバナーを描画します。
    ///
    /// 責務: エラー（赤）または完了通知（緑）をシート上部へインライン表示します。
    @ViewBuilder
    private func inlineBannerView(for banner: VehiclePIDSettingsPresentation.ReprobeBanner) -> some View {
        switch banner {
        case let .error(key):
            bannerContainer(
                key: key,
                systemImage: "exclamationmark.triangle.fill",
                tint: DesignColorTokens.destructiveRed
            )
            .accessibilityIdentifier("macos-pid-reprobe-error-banner")
        case let .notice(key):
            bannerContainer(
                key: key,
                systemImage: "checkmark.circle.fill",
                tint: DesignColorTokens.connectedGreen
            )
            .accessibilityIdentifier("macos-pid-reprobe-notice-banner")
        }
    }

    /// 統一されたインライン通知バナーコンテナです。
    ///
    /// 責務: 指定色とアイコンでメッセージ行を控えめな角丸カードとして描画します。
    private func bannerContainer(
        key: String,
        systemImage: String,
        tint: Color
    ) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.sm)
        return HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption.weight(.medium))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DesignSpacingTokens.md)
        .padding(.vertical, DesignSpacingTokens.sm)
        .background(tint.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
    }
}
#endif
