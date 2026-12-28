import ZD8Domain

/// 設定画面から通知する OBD ポーリングプリセットの操作です。
enum OBDPollingPresetAction: Equatable, Sendable {
    /// プリセットの選択肢が選ばれたことを通知します。
    case presetSelected(OBDPollingPreset)
    /// 端末ローカル保存先から最新の設定を読み直し、表示状態へ反映します。
    case reloadPreference
}
