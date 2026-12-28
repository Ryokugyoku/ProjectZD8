import ZD8Domain

/// OBD ポーリングプリセットを端末ローカルに保持する保存境界です。
///
/// 取得ループが取得開始時点に読むため、メインアクター以外からも呼べます。
nonisolated protocol OBDPollingPresetPreferencePort: Sendable {
    /// 保存済みのプリセットを読み込みます。
    ///
    /// 責務: 端末ローカルに保存されたプリセットを1件返します。
    /// - Returns: 保存済みのプリセット。未保存または解釈できない値の場合は `OBDPollingPreset.standard`。
    func load() -> OBDPollingPreset

    /// プリセットを保存します。
    ///
    /// 責務: 1件のプリセットを端末ローカルへ置き換えて保存します。
    /// - Parameter preset: 保存するプリセット。
    func save(_ preset: OBDPollingPreset)

    /// 保存済みのプリセットを削除します。
    ///
    /// 責務: 端末ローカルの設定を未保存状態へ戻します。
    func remove()
}
