import SwiftUI

/// Dynamic Type に追従する標準 SwiftUI タイポグラフィトークン群です。
enum DesignTypographyTokens {
    /// 大きな導入見出し・ヒーロータイトル用フォントです。
    nonisolated static let displayTitle: Font = .largeTitle.weight(.bold)
    /// 画面タイトル用フォントです。
    nonisolated static let screenTitle: Font = .title.weight(.semibold)
    /// セクション見出し用フォントです。
    nonisolated static let sectionTitle: Font = .title3.weight(.semibold)
    /// カード見出し・項目タイトル用フォントです。
    nonisolated static let cardTitle: Font = .headline
    /// 標準本文用フォントです。
    nonisolated static let body: Font = .body
    /// 補足説明・強調本文用フォントです。
    nonisolated static let callout: Font = .callout
    /// 副見出し・リスト補助行用フォントです。
    nonisolated static let subheadline: Font = .subheadline
    /// 注記・メタ情報用フォントです。
    nonisolated static let footnote: Font = .footnote
    /// 最小補足ラベル用フォントです。
    nonisolated static let caption: Font = .caption
    /// テレメトリや集計 KPI の数値表示用フォントです（丸文字・等幅数字）。
    nonisolated static let kpiValue: Font = .system(.title, design: .rounded, weight: .bold).monospacedDigit()
    /// KPI 数値に添える単位ラベル用フォントです。
    nonisolated static let kpiUnit: Font = .caption.weight(.semibold)
}

/// 任意のフォントへ等幅数字（`.monospacedDigit()`）を適用する補助モディファイアです。
private struct DesignNumericFontModifier: ViewModifier {
    /// 適用する基準フォントです。
    let font: Font

    /// 対象 View に等幅数字付きフォントを適用します。
    ///
    /// 責務: 指定フォントと `.monospacedDigit()` を組み合わせて数値の横幅ブレを防ぎます。
    /// - Parameter content: 装飾対象の View。
    /// - Returns: 等幅数字フォントが適用された View。
    func body(content: Content) -> some View {
        content
            .font(font.monospacedDigit())
            .monospacedDigit()
    }
}

extension View {
    /// 等幅数字（tabular-nums）を有効にしたデザインシステムフォントを適用します。
    ///
    /// 責務: 数値・時刻・距離・トルク表示の桁揺れを防ぐフォント指定を簡潔に付与します。
    /// - Parameter font: 適用する基準フォント。既定値は `DesignTypographyTokens.body` です。
    /// - Returns: 等幅数字フォントを適用した View。
    func designNumericFont(_ font: Font = DesignTypographyTokens.body) -> some View {
        modifier(DesignNumericFontModifier(font: font))
    }
}
