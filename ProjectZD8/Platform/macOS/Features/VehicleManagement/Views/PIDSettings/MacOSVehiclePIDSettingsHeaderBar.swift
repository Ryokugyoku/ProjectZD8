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

    /// タイトル・件数概要・フィルタ・再探索ボタン・閉じるボタンを配置した最上段です（狭幅時は 2 段へ折り返します）。
    private var topActionRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignSpacingTokens.md) {
                titleSummaryBlock
                Spacer(minLength: DesignSpacingTokens.md)
                filterPicker
                reprobeButton
                closeButton
            }

            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                HStack(spacing: DesignSpacingTokens.md) {
                    titleSummaryBlock
                    Spacer(minLength: 0)
                    closeButton
                }
                HStack(spacing: DesignSpacingTokens.md) {
                    filterPicker
                    Spacer(minLength: DesignSpacingTokens.sm)
                    reprobeButton
                }
            }
        }
    }

    /// シート見出しと有効件数サマリーです。
    private var titleSummaryBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("garage.pid_settings.title")
                .font(DesignTypographyTokens.screenTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
            Text("garage.pid_settings.summary \(loadIndicator.totalEnabledCount) \(totalItemCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .lineLimit(1)
        }
    }

    /// 収集状態を切り替えるセグメントフィルタピッカーです。
    private var filterPicker: some View {
        Picker("garage.pid_settings.filter", selection: $filter) {
            ForEach(VehiclePIDSelectionContent.FilterOption.allCases) { option in
                Text(LocalizedStringKey(option.titleKey)).tag(option)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(
            minWidth: MacOSVehicleManagementMetrics.pidSettingsFilterPickerMinWidth,
            maxWidth: MacOSVehicleManagementMetrics.pidSettingsFilterPickerMaxWidth
        )
        .accessibilityIdentifier("macos-pid-filter-picker")
    }

    /// シートを閉じるボタンです。
    private var closeButton: some View {
        Button("common.close") {
            send(.pidSettingsClosed)
        }
        .buttonStyle(.bordered)
        .fixedSize(horizontal: true, vertical: false)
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .disabled(!canReprobe)
        .accessibilityIdentifier("macos-pid-reprobe-button")
    }

    /// 実数のみで負荷内訳を表示するサマリーバーです（狭幅時は 2 行へ折り返します）。
    private var loadSummaryBar: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DesignSpacingTokens.sm) {
                totalLoadPill
                highFrequencyLoadPill
                backgroundExperimentalLoadPill
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    totalLoadPill
                    highFrequencyLoadPill
                    Spacer(minLength: 0)
                }
                backgroundExperimentalLoadPill
            }
        }
        .accessibilityIdentifier("macos-pid-load-indicator")
    }

    /// 有効 PID 総数の負荷ピルです。
    private var totalLoadPill: some View {
        loadMetricPill(
            key: "garage.pid_settings.load.total \(loadIndicator.totalEnabledCount)",
            tint: DesignColorTokens.accentCyan
        )
    }

    /// 高頻度 PID 件数の負荷ピルです。
    private var highFrequencyLoadPill: some View {
        loadMetricPill(
            key: "garage.pid_settings.load.high_frequency \(loadIndicator.highFrequencyEnabledCount)",
            tint: loadIndicator.isElevatedLoad
                ? DesignColorTokens.warningPeakOrange
                : DesignColorTokens.textSecondary
        )
    }

    /// 裏収集・実験 PID 件数の負荷ピルです。
    private var backgroundExperimentalLoadPill: some View {
        loadMetricPill(
            key: "garage.pid_settings.load.background_experimental \(loadIndicator.backgroundExperimentalEnabledCount)",
            tint: DesignColorTokens.textSecondary
        )
    }

    /// 実数指標を表示する等幅数字ピルです。
    ///
    /// 責務: 1 指標の現在件数をカプセルと等幅数字で視認性よく表示します。
    private func loadMetricPill(key: LocalizedStringKey, tint: Color) -> some View {
        Text(key)
            .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
            .foregroundStyle(tint)
            .lineLimit(1)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(tint.opacity(0.12), in: Capsule(style: DesignRadiusTokens.cornerStyle))
    }

    /// 通常走行モードと探索・収集モードを切り替えるセグメント設定行です（狭幅時は 2 段へ折り返します）。
    private var collectionModeRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: DesignSpacingTokens.md) {
                    collectionModeTitle
                    Spacer(minLength: DesignSpacingTokens.md)
                    collectionModeSavingIndicator
                    collectionModePicker
                }

                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    HStack(spacing: DesignSpacingTokens.sm) {
                        collectionModeTitle
                        collectionModeSavingIndicator
                        Spacer(minLength: 0)
                    }
                    collectionModePicker
                }
            }
            Text("garage.pid_settings.collection_mode.description")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 収集モード見出しテキストです。
    private var collectionModeTitle: some View {
        Text("garage.pid_settings.collection_mode.title")
            .font(DesignTypographyTokens.subheadline.weight(.medium))
            .foregroundStyle(DesignColorTokens.textPrimary)
            .lineLimit(1)
    }

    /// 収集モード保存中に表示するインジケータです。
    @ViewBuilder
    private var collectionModeSavingIndicator: some View {
        if isSavingCollectionMode {
            ProgressView()
                .controlSize(.small)
                .accessibilityIdentifier("macos-pid-collection-mode-saving")
        }
    }

    /// 通常走行・探索収集を切り替えるセグメントピッカーです。
    private var collectionModePicker: some View {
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

    /// 実験的 PID 表示トグルと次回接続時反映の注記行です（狭幅時は縦積みへ折り返します）。
    private var controlsRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.lg) {
                experimentalToggle
                    .frame(minWidth: 340, idealWidth: 420, alignment: .leading)
                Spacer(minLength: DesignSpacingTokens.md)
                nextConnectionNote(alignment: .trailing)
                    .frame(minWidth: 220, idealWidth: 260, alignment: .trailing)
            }

            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                experimentalToggle
                nextConnectionNote(alignment: .leading)
            }
        }
    }

    /// 実験的／検証 PID の表示切り替えスイッチです。
    private var experimentalToggle: some View {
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
                    .fixedSize(horizontal: false, vertical: true)
                Text("garage.pid_settings.experimental_toggle.note")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .toggleStyle(.switch)
        .tint(DesignColorTokens.accentCyan)
        .accessibilityIdentifier("macos-pid-experimental-toggle")
    }

    /// 次回車両接続時から設定が反映される旨の補足注記を生成します。
    ///
    /// 責務: 横並び時は右揃え、狭幅の縦積み時は左揃えで注記文を折り返し表示します。
    private func nextConnectionNote(alignment: TextAlignment) -> some View {
        Text("garage.pid_settings.next_connection_note")
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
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
