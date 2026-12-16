#if os(iOS)
import SwiftUI

/// iOS設定画面の「一般」セクション（表示言語・外観モード）を描画します。
struct IOSSettingsGeneralSection: View {
    /// 現在の表示言語です。
    let language: SettingsLanguage

    /// 現在の外観モードです。
    let appearance: SettingsAppearance

    /// 表示言語の変更を通知するクロージャです。
    let selectLanguage: (SettingsLanguage) -> Void

    /// 外観モードの変更を通知するクロージャです。
    let selectAppearance: (SettingsAppearance) -> Void

    /// 「一般」セクションの言語・外観行を提供します。
    ///
    /// 責務: `.insetGrouped` リスト内で表示言語と外観モードの切替行を描画します。
    var body: some View {
        Section {
            languageRow
            appearanceRow
        } header: {
            Text("settings.section.general")
        }
    }

    /// 表示言語の行です。UIテスト互換のためセグメントピッカーを維持します。
    private var languageRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(systemImage: "globe", backgroundColor: DesignColorTokens.accentCyan)

                VStack(alignment: .leading, spacing: 2) {
                    Text("settings.language.title")
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("settings.language.description")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }

            Picker(
                "settings.language.title",
                selection: Binding(
                    get: { language },
                    set: { selectLanguage($0) }
                )
            ) {
                ForEach(SettingsLanguage.allCases) { candidate in
                    Text(candidate.title).tag(candidate)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ios-settings-language")
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }

    /// 外観モードの行です。
    private var appearanceRow: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
            HStack(spacing: DesignSpacingTokens.md) {
                IOSSettingsIconBadge(
                    systemImage: "circle.lefthalf.filled",
                    backgroundColor: DesignColorTokens.textPrimary,
                    foregroundColor: DesignColorTokens.backgroundElevated
                )

                VStack(alignment: .leading, spacing: 2) {
                    Text("settings.appearance.title")
                        .font(DesignTypographyTokens.body)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    Text("settings.appearance.description")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }

            HStack(spacing: DesignSpacingTokens.sm) {
                ForEach(SettingsAppearance.allCases) { candidate in
                    IOSSettingsAppearanceButton(appearance: candidate, isSelected: appearance == candidate) {
                        selectAppearance(candidate)
                    }
                }
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
    }
}
#endif
