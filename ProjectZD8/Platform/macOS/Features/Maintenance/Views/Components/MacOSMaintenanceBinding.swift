#if os(macOS)
import SwiftUI

/// 値のプロパティを、変更後の値を通知するBindingへ変える部品です。
enum MacOSMaintenanceBinding {
    /// 値の1プロパティを読み書きするBindingを作ります。
    ///
    /// 責務: 書き込みのたびに、変更後の値全体を通知します。
    /// - Parameters:
    ///   - root: 現在の値。
    ///   - keyPath: 読み書きするプロパティ。
    ///   - onChange: 変更後の値を受け取る処理。
    /// - Returns: SwiftUIの入力欄へ渡すBinding。
    static func make<Root, Value>(
        _ root: Root,
        _ keyPath: WritableKeyPath<Root, Value>,
        onChange: @escaping (Root) -> Void
    ) -> Binding<Value> {
        Binding(
            get: { root[keyPath: keyPath] },
            set: { value in
                var changed = root
                changed[keyPath: keyPath] = value
                onChange(changed)
            }
        )
    }
}
#endif
