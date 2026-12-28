#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS設定画面の「OBD 接続と記録」セクションを描画します。
struct MacOSSettingsOBDSection: View {
    /// スクロール対象として使うアダプター設定行グループの識別子です。
    static let adapterScrollID = "macos-settings-adapter-card"

    /// 注目要求アニメーションの最大水平移動量（pt）です。
    private static let attentionShakeAmplitude: CGFloat = 8

    /// アダプター種別アイコン枠の一辺（pt）です。
    private static let adapterIconSize: CGFloat = 32

    /// 役割バッジの文字サイズ（pt）です。
    private static let adapterBadgeFontSize: CGFloat = 10

    /// 接続役割ごとに選択されているアダプターです。
    let selectedAdapters: [AdapterConnectionRole: DiscoveredAdapter]

    /// 保存済みのプライマリーアダプター設定です。
    let defaultAdapterPreference: DefaultAdapterPreference?

    /// 注目要求の横振動アニメーション進行値です。
    let attentionProgress: CGFloat

    /// 「エンジン停止とみなす時間」区画の表示内容です。
    let vehicleOffSection: VehicleOffDetectionSettingsSection

    /// 「OBD ポーリングプリセット」区画の表示内容です。
    let pollingPresetSection: OBDPollingPresetSettingsSection

    /// アダプタースロットの選択が求められたことを通知するクロージャです。
    let requestAdapterSelection: (AdapterConnectionRole) -> Void

    /// エンジン停止判定時間の選択を通知するクロージャです。
    let selectVehicleOffDelay: (VehicleOffDetectionDelay) -> Void

    /// OBD ポーリングプリセットの選択を通知するクロージャです。
    let selectPollingPreset: (OBDPollingPreset) -> Void

    /// 「OBD 接続と記録」セクションのアダプター選択行、エンジン停止判定行、およびポーリングプリセット行を提供します。
    ///
    /// 責務: プライマリー／セカンダリーアダプター行、エンジン停止判定、およびポーリングプリセットを `.grouped` フォームセクションとして描画します。
    var body: some View {
        Section {
            adapterRows
            vehicleOffRow
            pollingPresetRow
        } header: {
            Text("settings.section.obd")
        }
    }

    /// プライマリー／セカンダリーのアダプター選択行グループです。
    private var adapterRows: some View {
        VStack(spacing: 0) {
            adapterRow(for: .primary)
            Divider()
                .padding(.vertical, DesignSpacingTokens.sm)
            adapterRow(for: .secondary)
        }
        .id(Self.adapterScrollID)
        .modifier(AttentionShakeEffect(progress: attentionProgress, amplitude: Self.attentionShakeAmplitude))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(Self.adapterScrollID)
    }

    /// エンジン停止判定の選択行です。
    private var vehicleOffRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(VehicleOffDetectionSettingsSection.titleKey))
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(VehicleOffDetectionSettingsSection.descriptionKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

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
            .pickerStyle(.segmented)
            .accessibilityIdentifier("macos-settings-vehicle-off-delay")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-settings-vehicle-off")
    }

    /// OBD ポーリングプリセットの選択行です。
    private var pollingPresetRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(OBDPollingPresetSettingsSection.titleKey))
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(OBDPollingPresetSettingsSection.descriptionKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker(
                LocalizedStringKey(OBDPollingPresetSettingsSection.titleKey),
                selection: Binding(
                    get: { pollingPresetSection.selectedPreset },
                    set: { selectPollingPreset($0) }
                )
            ) {
                ForEach(pollingPresetSection.presets) { preset in
                    Text(LocalizedStringKey(OBDPollingPresetSettingsSection.titleKey(for: preset))).tag(preset)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityIdentifier("macos-settings-polling-preset-picker")

            Text(LocalizedStringKey(OBDPollingPresetSettingsSection.summaryKey(for: pollingPresetSection.selectedPreset)))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-settings-polling-preset")
    }

    /// 1件のアダプタースロット行を生成します。
    ///
    /// 責務: 役割・説明・選択ボタンをmacOSフォーム行として描画し、UIテスト互換識別子を維持します。
    /// - Parameter slot: 行が表すアダプタースロット。
    /// - Returns: アダプター設定行。
    private func adapterRow(for slot: AdapterConnectionRole) -> some View {
        let isPrimary = slot == .primary

        return HStack(spacing: DesignSpacingTokens.md) {
            Image(systemName: slot.systemImage)
                .font(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(isPrimary ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                .frame(width: Self.adapterIconSize, height: Self.adapterIconSize)
                .background(
                    isPrimary ? DesignColorTokens.accentCyan.opacity(0.14) : DesignColorTokens.backgroundSecondary,
                    in: Circle()
                )
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(slot.title)
                        .font(DesignTypographyTokens.body.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)

                    Text(slot.badge)
                        .font(.system(size: Self.adapterBadgeFontSize, weight: .bold))
                        .foregroundStyle(isPrimary ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
                        .padding(.horizontal, DesignSpacingTokens.sm)
                        .padding(.vertical, 2)
                        .background(
                            isPrimary ? DesignColorTokens.accentCyan.opacity(0.14) : DesignColorTokens.backgroundSecondary,
                            in: Capsule()
                        )
                }

                adapterDescription(for: slot)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            Button("settings.adapter.select") {
                requestAdapterSelection(slot)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel(slot.title)
            .accessibilityHint(Text("settings.adapter.select"))
            .accessibilityIdentifier("macos-settings-adapter-\(slot.rawValue)")
        }
    }

    /// アダプタースロットに対応する現在の設定内容を返します。
    ///
    /// 責務: 共通の純粋型 `AdapterSlotSettingsDescription` で説明を解決し、表示用 `Text` へ変換します。
    /// - Parameter slot: 表示対象のアダプタースロット。
    /// - Returns: 選択済み名称または未選択を示す文言。
    private func adapterDescription(for slot: AdapterConnectionRole) -> Text {
        switch AdapterSlotSettingsDescription(
            slot: slot,
            selectedAdapters: selectedAdapters,
            defaultAdapterPreference: defaultAdapterPreference
        ) {
        case let .adapterName(name): Text(verbatim: name)
        case let .localizationKey(key): Text(LocalizedStringKey(key))
        }
    }
}
#endif
