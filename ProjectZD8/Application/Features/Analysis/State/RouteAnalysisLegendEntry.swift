/// 地図の凡例の1項目です。
nonisolated struct RouteAnalysisLegendEntry: Identifiable, Equatable, Sendable {
    /// 凡例の中で一意な番号(表示順)です。
    let id: Int
    /// 項目の色の分類です。
    let category: RouteAnalysisColorCategory
    /// 項目の文字(範囲の数値と単位など)です。
    let text: String
    /// ローカライズキーで解決する項目に使うキーです（`text` より優先して View 側で解決します）。
    let textKey: String?

    /// 凡例の項目を生成します。
    ///
    /// 責務: 表示順番号・色分類・表示文字列および任意のローカライズキーを保持します。
    /// - Parameters:
    ///   - id: 凡例内の表示順番号。
    ///   - category: 項目の色の分類。
    ///   - text: 項目の文字。
    ///   - textKey: ローカライズキー（省略時は `nil`）。
    init(id: Int, category: RouteAnalysisColorCategory, text: String, textKey: String? = nil) {
        self.id = id
        self.category = category
        self.text = text
        self.textKey = textKey
    }
}
