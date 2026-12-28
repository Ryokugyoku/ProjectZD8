#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS設定画面の「OBD 接続と記録」セクションを描画します。
struct IOSSettingsOBDSection: View {
    /// スクロール対象として使うアダプター設定行グループの識別子です。
    static let adapterScrollID = "ios-settings-adapter-card"

    /// 接続役割ごとに選択されているアダプターです。
    let selectedAdapters: [AdapterConnectionRole: DiscoveredAdapter]

    /// 保存済みのプライマリーアダプター設定です。
    let defaultAdapterPreference: DefaultAdapterPreference?

    /// 常駐リンク監視の現在状態です。
    var supervisionState: AdapterLinkSupervisionState = .standby

    /// 常駐BLEリンクの現在状態です。
    var linkState: AdapterLinkState = .idle

    /// 注目要求の横振動アニメーション進行値です。
    let attentionProgress: CGFloat

    /// 車両検知時の記録開始セクション内容です。
    let automaticRecordingSection: AutomaticRecordingSettingsSection

    /// 走行ルート記録セクション内容です。
    let routeRecordingSection: RouteRecordingSettingsSection

    /// エンジン停止判定セクション内容です。
    let vehicleOffSection: VehicleOffDetectionSettingsSection

    /// OBD ポーリングプリセット設定セクション内容です。
    let pollingPresetSection: OBDPollingPresetSettingsSection

    /// アダプタースロット選択が求められたことを通知するクロージャです。
    let requestAdapterSelection: (AdapterConnectionRole) -> Void

    /// 記録開始方法の選択を通知するクロージャです。
    let selectAutomaticRecording: (AutomaticRecordingChoice) -> Void

    /// 走行ルート記録の切り替えを通知するクロージャです。
    let toggleRouteRecording: (Bool) -> Void

    /// エンジン停止判定時間の選択を通知するクロージャです。
    let selectVehicleOffDelay: (VehicleOffDetectionDelay) -> Void

    /// ポーリングプリセットの選択を通知するクロージャです。
    let selectPollingPreset: (OBDPollingPreset) -> Void

    /// 「OBD 接続と記録」セクションの5項目を提供します。
    ///
    /// 責務: アダプター設定・自動記録・走行ルート・エンジン停止判定・ポーリングプリセットを `.insetGrouped` セクションとして描画します。
    var body: some View {
        Section {
            adapterRows
            automaticRecordingRow
            routeRecordingRow
            vehicleOffRow
            IOSSettingsPollingPresetRow(section: pollingPresetSection, selectPreset: selectPollingPreset)
        } header: {
            Text("settings.section.obd")
        }
    }

    /// プライマリー／セカンダリーのアダプター選択行です。既存UIテスト互換識別子と注目振動を維持します。
    private var adapterRows: some View {
        VStack(spacing: 0) {
            adapterRow(for: .primary)
            Divider()
                .padding(.leading, DesignSpacingTokens.lg + IOSSettingsMetrics.iconBadgeSize + DesignSpacingTokens.md)
            adapterRow(for: .secondary)
        }
        .listRowInsets(EdgeInsets())
        .id(Self.adapterScrollID)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(Self.adapterScrollID)
        .modifier(AttentionShakeEffect(progress: attentionProgress, amplitude: IOSSettingsMetrics.attentionShakeAmplitude))
    }

    /// 車両検知時の記録開始行です。
    private var automaticRecordingRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(
                    systemImage: "dot.radiowaves.left.and.right",
                    backgroundColor: DesignColorTokens.destructiveRed
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(AutomaticRecordingSettingsSection.titleKey))
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LocalizedStringKey(AutomaticRecordingSettingsSection.descriptionKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(spacing: DesignSpacingTokens.sm) {
                ForEach(automaticRecordingSection.choices) { choice in
                    IOSSettingsAutomaticRecordingChoiceRow(
                        choice: choice,
                        isSelected: automaticRecordingSection.isSelected(choice),
                        select: { selectAutomaticRecording(choice) }
                    )
                }
                terminationNotice
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-settings-automatic-recording")
    }

    /// 走行ルート記録行です。
    private var routeRecordingRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            Toggle(
                isOn: Binding(
                    get: { routeRecordingSection.isEnabled },
                    set: { toggleRouteRecording($0) }
                )
            ) {
                HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                    IOSSettingsIconBadge(systemImage: "location.fill", backgroundColor: DesignColorTokens.accentCyan)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalizedStringKey(RouteRecordingSettingsSection.toggleKey))
                            .font(DesignTypographyTokens.body)
                            .foregroundStyle(DesignColorTokens.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(LocalizedStringKey(RouteRecordingSettingsSection.descriptionKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .tint(DesignColorTokens.connectedGreen)
            .accessibilityIdentifier("ios-settings-route-recording-toggle")

            IOSSettingsRouteRecordingStatusNotice(section: routeRecordingSection)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-settings-route-recording")
    }

    /// エンジン停止判定行です。
    private var vehicleOffRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(
                    systemImage: "engine.combustion",
                    backgroundColor: DesignColorTokens.warningPeakOrange
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(VehicleOffDetectionSettingsSection.titleKey))
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LocalizedStringKey(VehicleOffDetectionSettingsSection.descriptionKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            vehicleOffDelayPicker
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-settings-vehicle-off")
    }

    /// エンジン停止判定の待機時間をメニューで選択するピッカーです。
    private var vehicleOffDelayPicker: some View {
        Picker(
            LocalizedStringKey(VehicleOffDetectionSettingsSection.titleKey),
            selection: Binding(
                get: { vehicleOffSection.selectedDelay },
                set: { selectVehicleOffDelay($0) }
            )
        ) {
            ForEach(vehicleOffSection.choices) { delay in
                Text(LocalizedStringKey(VehicleOffDetectionSettingsSection.titleKey(for: delay))).tag(delay)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .tint(DesignColorTokens.accentCyan)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(DesignColorTokens.backgroundSecondary, in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
        .overlay {
            DesignRadiusTokens.shape(DesignRadiusTokens.md)
                .stroke(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityIdentifier("ios-settings-vehicle-off-delay")
    }

    /// アプリスイッチャー終了時の案内表示です。
    private var terminationNotice: some View {
        Label(
            LocalizedStringKey(AutomaticRecordingSettingsSection.terminationNoticeKey),
            systemImage: "info.circle"
        )
        .font(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.backgroundSecondary, in: DesignRadiusTokens.shape(DesignRadiusTokens.md))
        .accessibilityIdentifier("ios-settings-automatic-recording-termination-notice")
    }

    /// 1件のアダプタースロット行を生成します。
    ///
    /// 責務: スロットの説明を解決し、押下時に該当スロットの選択導線を呼び出します。
    /// - Parameter slot: 表示対象のアダプタースロット。
    /// - Returns: アダプター設定行。
    private func adapterRow(for slot: AdapterConnectionRole) -> some View {
        IOSSettingsAdapterRow(
            slot: slot,
            description: AdapterSlotSettingsDescription(
                slot: slot,
                selectedAdapters: selectedAdapters,
                defaultAdapterPreference: defaultAdapterPreference
            ),
            status: AdapterSlotSettingsStatus(
                slot: slot,
                selectedAdapters: selectedAdapters,
                defaultAdapterPreference: defaultAdapterPreference,
                supervisionState: supervisionState,
                linkState: linkState
            )
        ) {
            requestAdapterSelection(slot)
        }
    }
}
#endif
