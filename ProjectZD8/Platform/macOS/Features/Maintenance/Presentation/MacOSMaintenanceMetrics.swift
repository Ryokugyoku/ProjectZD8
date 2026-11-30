#if os(macOS)
import CoreGraphics

/// macOSの整備画面で使う寸法です。AppShellの倍率から作ります。
struct MacOSMaintenanceMetrics: Equatable {
    /// AppShellから受け取った表示倍率です。
    let scale: CGFloat

    /// 左ペインの最小幅です。
    var sidebarMinWidth: CGFloat { 280 * scale }
    /// 左ペインの理想幅です。
    var sidebarIdealWidth: CGFloat { 340 * scale }
    /// 左ペインの最大幅です。
    var sidebarMaxWidth: CGFloat { 400 * scale }
    /// 左ペインの内側の余白です。
    var sidebarPadding: CGFloat { 18 * scale }
    /// 左ペイン内の区画の間隔です。
    var sidebarSpacing: CGFloat { 14 * scale }
    /// 記録カードどうしの間隔です。
    var cardSpacing: CGFloat { 9 * scale }
    /// カードの内側の余白です。
    var cardPadding: CGFloat { 12 * scale }
    /// カードの角丸です。
    var cardCornerRadius: CGFloat { 14 * scale }
    /// 入力ペインの内側の余白です。
    var editorPadding: CGFloat { 28 * scale }
    /// 入力ペインの内容の最大幅です。
    var editorMaxWidth: CGFloat { 900 * scale }
    /// 入力ペイン内の区画の間隔です。
    var editorSpacing: CGFloat { 22 * scale }
    /// 入力ペインのツールバーの高さです。
    var toolbarHeight: CGFloat { 64 * scale }
    /// 入力欄のラベル列の幅です。
    var fieldLabelWidth: CGFloat { 150 * scale }
    /// 数値欄の幅です。
    var numberFieldWidth: CGFloat { 120 * scale }
    /// 写真サムネイルの辺です。
    var photoThumbnailSize: CGFloat { 105 * scale }
    /// 画像を取得できていない写真の説明文の余白です。
    static let photoUnavailablePadding: CGFloat = 4
    /// 明細に紐づける小さな写真の辺です。
    var linkedPhotoSize: CGFloat { 44 * scale }
    /// 案内の大きなアイコンの大きさです。
    var overviewSymbolSize: CGFloat { 54 * scale }
    /// 案内の余白です。
    var overviewPadding: CGFloat { 42 * scale }
    /// 案内の文章の最大幅です。
    var overviewTextMaxWidth: CGFloat { 580 * scale }
    /// 記録の始め方シートの幅です。
    var entrySheetWidth: CGFloat { 560 * scale }
    /// 記録の始め方シートの高さです。
    var entrySheetHeight: CGFloat { 620 * scale }
    /// 部品別履歴シートの幅です。
    var historySheetWidth: CGFloat { 520 * scale }
    /// 部品別履歴シートの高さです。
    var historySheetHeight: CGFloat { 520 * scale }
    /// 部品選択の一覧の高さです。
    var partSelectorHeight: CGFloat { 260 * scale }
    /// チェックリストの✓ボタンの一辺です。
    var checkButtonSize: CGFloat { 26 * scale }
    /// 段階締めの数値欄の幅です。
    var stepValueWidth: CGFloat { 90 * scale }
    /// 傷の車の図の幅と高さの比(幅 / 高さ)です。
    var diagramAspectRatio: CGFloat { 0.62 }
    /// 傷の車の図の最大の幅です。
    var diagramMaxWidth: CGFloat { 240 * scale }
    /// 一覧の左ペインに出す傷の車の図の最大の幅です。
    var sidebarDiagramMaxWidth: CGFloat { 170 * scale }
    /// 車の図の領域の角丸です。
    var diagramRegionCornerRadius: CGFloat { 4 * scale }
    /// 車の図の車体の輪郭の角丸です。
    var diagramBodyCornerRadius: CGFloat { 36 * scale }
    /// 車の図の車体の輪郭の左端(図の幅に対する割合)です。
    var diagramBodyX: CGFloat { 0.15 }
    /// 車の図の車体の輪郭の幅(図の幅に対する割合)です。
    var diagramBodyWidth: CGFloat { 0.7 }
    /// 未修理の印の点の直径です。
    var diagramMarkerSize: CGFloat { 12 * scale }
    /// 未修理の印を押せる範囲の一辺です。
    var diagramMarkerTapSize: CGFloat { 24 * scale }
    /// 同じ場所に複数の印がある時の、印どうしのずらし幅です。
    var diagramMarkerStep: CGFloat { 8 * scale }
    /// 傷の種類チップの最小の幅です。
    var damageChipMinWidth: CGFloat { 110 * scale }
    /// 見出しの文字サイズです。
    var titleFontSize: CGFloat { 24 * scale }
    /// 案内の見出しの文字サイズです。
    var overviewTitleFontSize: CGFloat { 30 * scale }
    /// 入力ペインの見出しの文字サイズです。
    var editorTitleFontSize: CGFloat { 20 * scale }

    /// AppShellの倍率から寸法を作ります。
    ///
    /// 責務: 倍率を保持し、各寸法を倍率つきで返せるようにします。
    /// - Parameter scale: AppShellの表示倍率。
    init(scale: CGFloat) {
        self.scale = scale
    }
}
#endif
