#if os(macOS)
import CoreGraphics

/// macOS 接続履歴 2 ペインと詳細・絞り込み画面で用いる固定レイアウト寸法定数です。
enum MacOSConnectionHistoryMetrics {
    /// 左ペイン一覧の最小幅です。
    static let sidebarMinWidth: CGFloat = 290
    /// 左ペイン一覧の標準幅です。
    static let sidebarIdealWidth: CGFloat = 324
    /// 左ペイン一覧の最大幅です。
    static let sidebarMaxWidth: CGFloat = 390
    /// 右ペイン詳細の最小幅です。
    static let detailMinWidth: CGFloat = 460
    /// 詳細ペインおよび車両別一覧の最大コンテンツ幅です。
    static let detailMaxWidth: CGFloat = 920
    /// 左ペイン行アイコン枠の一辺です。
    static let rowIconSize: CGFloat = 32
    /// 詳細ヒーローアイコン枠の一辺です。
    static let heroIconSize: CGFloat = 44
    /// 学習準備カードアイコン枠の一辺です。
    static let trainingIconSize: CGFloat = 48
    /// 絞り込み Picker の最小幅です。
    static let filterPickerMinWidth: CGFloat = 150
    /// アップロード進捗バーの幅です。
    static let uploadProgressWidth: CGFloat = 72
    /// 警告三角アイコンの標準寸法です。
    static let warningIconSize: CGFloat = 16
    /// 走行ルートカード内の地図高さです。
    static let routeMapHeight: CGFloat = 280
    /// 走行ルートカード内の右列幅です。
    static let routeSideColumnWidth: CGFloat = 260
    /// 走行ルート取得中・エラー表示の最小高さです。
    static let routeStatusMinHeight: CGFloat = 140
    /// 走行ルート拡大シートの幅です。
    static let routeSheetWidth: CGFloat = 960
    /// 走行ルート拡大シートの高さです。
    static let routeSheetHeight: CGFloat = 680
    /// 走行ルート拡大シート下端の注記最大幅です。
    static let routeSheetNoticeMaxWidth: CGFloat = 390
}
#endif
