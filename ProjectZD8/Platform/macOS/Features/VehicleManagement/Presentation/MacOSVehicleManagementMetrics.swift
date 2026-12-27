#if os(macOS)
import CoreGraphics

/// macOS の車両管理画面および関連シートで用いる固定レイアウト寸法定数です。
enum MacOSVehicleManagementMetrics {
    /// 独自 PID 探索シートの最小幅です。
    static let pidExplorerSheetMinWidth: CGFloat = 740
    /// 独自 PID 探索シートの標準幅です。
    static let pidExplorerSheetIdealWidth: CGFloat = 960
    /// 独自 PID 探索シートの最大幅です。
    static let pidExplorerSheetMaxWidth: CGFloat = 1200
    /// 独自 PID 探索シートの最小高さです。
    static let pidExplorerSheetMinHeight: CGFloat = 480
    /// 独自 PID 探索シートの標準高さです。
    static let pidExplorerSheetIdealHeight: CGFloat = 640
    /// 独自 PID 探索シートの最大高さです。
    static let pidExplorerSheetMaxHeight: CGFloat = 860
    /// 車両 PID 設定シートの最小幅です。
    static let pidSettingsSheetMinWidth: CGFloat = 700
    /// 車両 PID 設定シートの標準幅です。
    static let pidSettingsSheetIdealWidth: CGFloat = 780
    /// 車両 PID 設定シートの最大幅です。
    static let pidSettingsSheetMaxWidth: CGFloat = 1040
    /// 車両 PID 設定シートの最小高さです。
    static let pidSettingsSheetMinHeight: CGFloat = 480
    /// 車両 PID 設定シートの標準高さです。
    static let pidSettingsSheetIdealHeight: CGFloat = 620
    /// 車両 PID 設定シートの最大高さです。
    static let pidSettingsSheetMaxHeight: CGFloat = 840
    /// 車両 PID 設定シート左側 5 系統サイドバーの幅です。
    static let pidSettingsSidebarWidth: CGFloat = 230
    /// 車両 PID 設定シート上部フィルタピッカーの最小幅です。
    static let pidSettingsFilterPickerMinWidth: CGFloat = 200
    /// 車両 PID 設定シート上部フィルタピッカーの最大幅です。
    static let pidSettingsFilterPickerMaxWidth: CGFloat = 260
    /// 独自 PID コミュニティ投稿・信頼性報告シートの最小幅です。
    static let pidExplorerSubmissionSheetMinWidth: CGFloat = 700
    /// 独自 PID コミュニティ投稿・信頼性報告シートの標準幅です。
    static let pidExplorerSubmissionSheetIdealWidth: CGFloat = 760
    /// 独自 PID コミュニティ投稿・信頼性報告シートの最大幅です。
    static let pidExplorerSubmissionSheetMaxWidth: CGFloat = 960
    /// 独自 PID コミュニティ投稿・信頼性報告シートの最小高さです。
    static let pidExplorerSubmissionSheetMinHeight: CGFloat = 480
    /// 独自 PID コミュニティ投稿・信頼性報告シートの標準高さです。
    static let pidExplorerSubmissionSheetIdealHeight: CGFloat = 540
    /// 独自 PID コミュニティ投稿・信頼性報告シートの最大高さです。
    static let pidExplorerSubmissionSheetMaxHeight: CGFloat = 760
    /// 車両諸元補完シートの最小幅です。
    static let specificationLookupSheetMinWidth: CGFloat = 640
    /// 車両諸元補完シートの標準幅です。
    static let specificationLookupSheetIdealWidth: CGFloat = 700
    /// 車両諸元補完シートの最大幅です。
    static let specificationLookupSheetMaxWidth: CGFloat = 880
    /// 車両諸元補完シートの最小高さです。
    static let specificationLookupSheetMinHeight: CGFloat = 480
    /// 車両諸元補完シートの標準高さです。
    static let specificationLookupSheetIdealHeight: CGFloat = 560
    /// 車両諸元補完シートの最大高さです。
    static let specificationLookupSheetMaxHeight: CGFloat = 760
}
#endif
