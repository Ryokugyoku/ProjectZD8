#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOS設定画面の「OBD 接続と記録」セクション内にポーリングプリセット設定行を描画します。
struct IOSSettingsPollingPresetRow: View {
    /// ポーリングプリセット設定セクションの現在状態です。
    let section: OBDPollingPresetSettingsSection

    /// プリセットの選択を通知するクロージャです。
    let selectPreset: (OBDPollingPreset) -> Void

    /// ポーリングプリセットの見出し、説明、選択ピッカーおよび選択中プリセットの概要を描画します。
    ///
    /// 責務: ポーリングプリセットの現在値と変更操作を Dynamic Type 対応の1行として提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(
                    systemImage: "speedometer",
                    backgroundColor: DesignColorTokens.accentCyan
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text(LocalizedStringKey(OBDPollingPresetSettingsSection.titleKey))
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(LocalizedStringKey(OBDPollingPresetSettingsSection.descriptionKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            presetPicker

            Text(LocalizedStringKey(OBDPollingPresetSettingsSection.summaryKey(for: section.selectedPreset)))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-settings-polling-preset")
    }

    /// ポーリングプリセットをメニューで選択するピッカーです。
    private var presetPicker: some View {
        Picker(
            LocalizedStringKey(OBDPollingPresetSettingsSection.titleKey),
            selection: Binding(
                get: { section.selectedPreset },
                set: { selectPreset($0) }
            )
        ) {
            ForEach(section.presets) { preset in
                Text(LocalizedStringKey(OBDPollingPresetSettingsSection.titleKey(for: preset))).tag(preset)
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
        .accessibilityIdentifier("ios-settings-polling-preset-picker")
    }
}
#endif
