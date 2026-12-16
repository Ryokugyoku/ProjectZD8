#if os(macOS)
import SwiftUI

/// macOS設定画面の「一般」セクション（表示言語・外観モード）を描画します。
struct MacOSSettingsGeneralSection: View {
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
    /// 責務: `.grouped` フォーム内で表示言語と外観モードの切替行を描画します。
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
        LabeledContent {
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
            .accessibilityIdentifier("macos-settings-language")
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.language.title")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("settings.language.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 外観モードの行です。
    private var appearanceRow: some View {
        LabeledContent {
            HStack(spacing: DesignSpacingTokens.xs) {
                ForEach(SettingsAppearance.allCases) { candidate in
                    appearanceButton(for: candidate)
                }
            }
            .padding(DesignSpacingTokens.xs)
            .background(DesignColorTokens.backgroundSecondary, in: DesignRadiusTokens.shape(DesignRadiusTokens.standard))
            .overlay {
                DesignRadiusTokens.shape(DesignRadiusTokens.standard)
                    .stroke(DesignColorTokens.separatorSubtle, lineWidth: 1)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("settings.appearance.title")
                    .font(DesignTypographyTokens.body)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("settings.appearance.description")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 1件の外観モードを選択するボタンを生成します。
    ///
    /// 責務: 選択状態が視覚およびアクセシビリティ特性で分かる外観切替ボタンを描画します。
    /// - Parameter candidate: ボタンが表す外観モード。
    /// - Returns: 選択状態付きの外観切替ボタン。
    private func appearanceButton(for candidate: SettingsAppearance) -> some View {
        let isSelected = appearance == candidate

        return Button {
            selectAppearance(candidate)
        } label: {
            HStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: candidate.systemImage)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                Text(candidate.title)
                    .font(DesignTypographyTokens.caption.weight(isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            .padding(.horizontal, DesignSpacingTokens.sm)
            .padding(.vertical, DesignSpacingTokens.xs)
            .background(
                isSelected ? DesignColorTokens.backgroundElevated : Color.clear,
                in: DesignRadiusTokens.shape(DesignRadiusTokens.sm)
            )
            .overlay {
                if isSelected {
                    DesignRadiusTokens.shape(DesignRadiusTokens.sm)
                        .stroke(DesignColorTokens.accentCyan.opacity(0.45), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("macos-settings-appearance-\(candidate.rawValue)")
    }
}
#endif
