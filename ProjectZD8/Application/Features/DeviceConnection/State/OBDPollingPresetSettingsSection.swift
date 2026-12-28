import ZD8Domain

/// 設定画面の「OBD ポーリングプリセット」区画に表示する内容です。
///
/// SwiftUI に依存せず、文言はローカライズキーで返します(View で `LocalizedStringKey` に変換します)。
struct OBDPollingPresetSettingsSection: Equatable, Sendable {
    /// 区画の見出しを表すローカライズキーです。
    static let titleKey = "settings.polling_preset.title"
    /// 区画の目的を補足するローカライズキーです。
    static let descriptionKey = "settings.polling_preset.description"

    /// 現在保存されているプリセットです。
    let selectedPreset: OBDPollingPreset

    /// 表示順に並べたプリセットの選択肢です。
    var presets: [OBDPollingPreset] { OBDPollingPreset.allCases }

    /// 保存済みのプリセットから区画内容を生成します。
    ///
    /// 責務: 現在のプリセットを選択状態の表示内容へ変換します。
    /// - Parameter selectedPreset: 保存済みのプリセット。
    init(selectedPreset: OBDPollingPreset) {
        self.selectedPreset = selectedPreset
    }

    /// 指定したプリセットが現在の保存値かどうかを返します。
    ///
    /// 責務: 1件の選択肢を選択状態の表示可否へ変換します。
    /// - Parameter preset: 判定するプリセット。
    /// - Returns: 保存値と一致する場合は `true`。
    func isSelected(_ preset: OBDPollingPreset) -> Bool {
        preset == selectedPreset
    }

    /// プリセットの表示名を表すローカライズキーを返します。
    ///
    /// 責務: 1件のプリセットを対応する表示名のローカライズキーへ写像します。
    /// - Parameter preset: 表示するプリセット。
    /// - Returns: ローカライズキー。
    static func titleKey(for preset: OBDPollingPreset) -> String {
        "settings.polling_preset.preset.\(preset.rawValue)"
    }

    /// プリセットの概要説明を表すローカライズキーを返します。
    ///
    /// 責務: 1件のプリセットを対応する概要説明のローカライズキーへ写像します。
    /// - Parameter preset: 表示するプリセット。
    /// - Returns: ローカライズキー。
    static func summaryKey(for preset: OBDPollingPreset) -> String {
        "settings.polling_preset.summary.\(preset.rawValue)"
    }
}
