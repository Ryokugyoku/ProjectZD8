#if os(macOS)
import CoreGraphics

/// macOS の整備画面で用いる固定レイアウト寸法定数です。
enum MacOSMaintenanceMetrics {
    /// 第 2 カラム一覧サイドバーの幅です。
    static let sidebarWidth: CGFloat = 276
    /// 第 3 カラム詳細ペインのコンテンツ最大幅です。
    static let detailMaxWidth: CGFloat = 760
    /// 編集シートの最小幅です。
    static let editorSheetMinWidth: CGFloat = 640
    /// 編集シートの標準幅です。
    static let editorSheetIdealWidth: CGFloat = 780
    /// 編集シートの最大幅です。
    static let editorSheetMaxWidth: CGFloat = 960
    /// 編集シートの最小高さです。
    static let editorSheetMinHeight: CGFloat = 480
    /// 編集シートの標準高さです。
    static let editorSheetIdealHeight: CGFloat = 680
    /// 編集シートの最大高さです。
    static let editorSheetMaxHeight: CGFloat = 840
    /// 入力欄のラベル列幅です。
    static let fieldLabelWidth: CGFloat = 148
    /// 数値入力欄の幅です。
    static let numberFieldWidth: CGFloat = 120
    /// 写真サムネイルの一辺です。
    static let photoThumbnailSize: CGFloat = 104
    /// 明細・締結に紐づける小さな写真サムネイルの一辺です。
    static let linkedPhotoSize: CGFloat = 44
    /// 記録の始め方シートの最小幅です。
    static let entrySheetMinWidth: CGFloat = 520
    /// 記録の始め方シートの標準幅です。
    static let entrySheetIdealWidth: CGFloat = 560
    /// 記録の始め方シートの最大幅です。
    static let entrySheetMaxWidth: CGFloat = 720
    /// 記録の始め方シートの最小高さです。
    static let entrySheetMinHeight: CGFloat = 460
    /// 記録の始め方シートの標準高さです。
    static let entrySheetIdealHeight: CGFloat = 600
    /// 記録の始め方シートの最大高さです。
    static let entrySheetMaxHeight: CGFloat = 760
    /// 部品別履歴シートの最小幅です。
    static let historySheetMinWidth: CGFloat = 480
    /// 部品別履歴シートの標準幅です。
    static let historySheetIdealWidth: CGFloat = 520
    /// 部品別履歴シートの最大幅です。
    static let historySheetMaxWidth: CGFloat = 680
    /// 部品別履歴シートの最小高さです。
    static let historySheetMinHeight: CGFloat = 420
    /// 部品別履歴シートの標準高さです。
    static let historySheetIdealHeight: CGFloat = 520
    /// 部品別履歴シートの最大高さです。
    static let historySheetMaxHeight: CGFloat = 720
    /// 部品選択リストの高さです。
    static let partSelectorHeight: CGFloat = 260
    /// チェックリストの✓ボタンの一辺です。
    static let checkButtonSize: CGFloat = 26
    /// 段階締めの数値欄幅です。
    static let stepValueWidth: CGFloat = 90
    /// 傷の車の図のアスペクト比（幅 / 高さ）です。
    static let diagramAspectRatio: CGFloat = 0.62
    /// 傷の車の図の最大幅です。
    static let diagramMaxWidth: CGFloat = 240
    /// 詳細ペインの傷図の最大幅です。
    static let overviewDiagramMaxWidth: CGFloat = 180
    /// 車の図の領域角丸です。
    static let diagramRegionCornerRadius: CGFloat = 4
    /// 車の図の車体輪郭角丸です。
    static let diagramBodyCornerRadius: CGFloat = 36
    /// 車の図の車体輪郭左端割合です。
    static let diagramBodyX: CGFloat = 0.15
    /// 車の図の車体輪郭幅割合です。
    static let diagramBodyWidth: CGFloat = 0.7
    /// 未修理マーカーの直径です。
    static let diagramMarkerSize: CGFloat = 12
    /// 未修理マーカーのクリック領域一辺です。
    static let diagramMarkerTapSize: CGFloat = 24
    /// 同位置マーカーのずらし幅です。
    static let diagramMarkerStep: CGFloat = 8
    /// 傷の種類チップの最小幅です。
    static let damageChipMinWidth: CGFloat = 110
    /// 領域フィルタバー左右端フェードの幅です。
    static let areaFilterFadeWidth: CGFloat = 20
}
#endif
