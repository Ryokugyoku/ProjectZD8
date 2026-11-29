#if os(macOS)
import SwiftUI

/// 傷の種類などの選択肢を、選択中だけシアンのチップとして並べます。
struct MacOSMaintenanceDamageChips<Value: Hashable>: View {
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics
    /// 並べる選択肢です。
    let values: [Value]
    /// 選択中の値です。
    let selected: Value?
    /// 選択肢の表示名のローカライズキーです。
    let titleKey: (Value) -> String
    /// 選択肢を押した時の処理です。
    let onSelect: (Value) -> Void

    /// 選択肢を折り返して並べます。
    ///
    /// 責務: 選択中かどうかでスタイルを変えたチップを並べ、選択を送ります。
    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: metrics.damageChipMinWidth), alignment: .leading)],
            alignment: .leading,
            spacing: 8 * metrics.scale
        ) {
            ForEach(values, id: \.self) { value in
                chip(value)
            }
        }
    }

    /// 1つの選択肢のチップです。
    @ViewBuilder
    private func chip(_ value: Value) -> some View {
        if selected == value {
            Button(LocalizedStringKey(titleKey(value))) { onSelect(value) }
                .buttonStyle(.borderedProminent)
                .tint(.cyan)
        } else {
            Button(LocalizedStringKey(titleKey(value))) { onSelect(value) }
                .buttonStyle(.bordered)
        }
    }
}
#endif
