#if os(iOS)
import SwiftUI
import ZD8Domain

/// 選択肢から複数を選ぶ入力欄です。
struct IOSMaintenanceMultiChoiceInput: View {
    /// 項目名のローカライズキーです。
    let titleKey: String
    /// 選べる選択肢です。
    let options: [MaintenanceFieldOption]
    /// 選択中の選択肢 ID です。
    let selectedIDs: [String]
    /// 選択が変わった時に新しい選択を渡す処理です。
    let onChange: ([String]) -> Void

    /// 項目名と、選択肢ごとのトグルを縦に並べます。
    ///
    /// 責務: 選択肢1件ごとに選択の入り切りを送ります。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            Text(LocalizedStringKey(titleKey))
            ForEach(options, id: \.id) { option in
                Toggle(LocalizedStringKey(option.localizationKey), isOn: binding(for: option.id))
                    .font(.subheadline)
            }
        }
    }

    /// 1つの選択肢の選択状態を読み書きする Binding です。
    ///
    /// 責務: 選択肢 ID の追加と削除を、選択済み一覧の更新へ変換します。
    /// - Parameter optionID: 選択肢 ID。
    /// - Returns: トグルへ渡す Binding。
    private func binding(for optionID: String) -> Binding<Bool> {
        Binding(
            get: { selectedIDs.contains(optionID) },
            set: { isOn in
                let others = selectedIDs.filter { $0 != optionID }
                onChange(isOn ? others + [optionID] : others)
            }
        )
    }
}
#endif
