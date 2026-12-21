import ZD8Domain
/// 解析の地図に描く内容(線・印・表示範囲・凡例)です。
nonisolated struct RouteAnalysisMapLayers: Equatable, Sendable {
    /// 色の区間ごとの線です。
    let lines: [RouteAnalysisMapLine]
    /// 端の印です。
    let markers: [RouteAnalysisMapMarker]
    /// 描ける点をすべて含む外接矩形です。点が無ければ `nil` です。
    let bounds: GeoBoundingBox?
    /// 凡例の項目です。
    let legend: [RouteAnalysisLegendEntry]
    /// 値が無い辺が1つ以上ある時に `true` です。
    let hasNoValueEdges: Bool
    /// 値が対応した点が1つ以上ある時に `true` です。
    let hasMatchedValues: Bool
    /// 環境レイヤー選択時に地図へ重ねる風向矢印です。
    let windArrows: [RouteAnalysisWindArrow]

    /// 地図に描く内容を生成します。
    ///
    /// 責務: 線・端の印・外接矩形・凡例・値有無フラグ・風向矢印を保持します（既存呼び出し互換のため風向矢印は既定空配列）。
    /// - Parameters:
    ///   - lines: 色の区間ごとの線。
    ///   - markers: 端の印。
    ///   - bounds: 描ける点を含む外接矩形。
    ///   - legend: 凡例の項目。
    ///   - hasNoValueEdges: 値が無い辺がある時に `true`。
    ///   - hasMatchedValues: 値が対応した点がある時に `true`。
    ///   - windArrows: 風向矢印配列。
    init(
        lines: [RouteAnalysisMapLine],
        markers: [RouteAnalysisMapMarker],
        bounds: GeoBoundingBox?,
        legend: [RouteAnalysisLegendEntry],
        hasNoValueEdges: Bool,
        hasMatchedValues: Bool,
        windArrows: [RouteAnalysisWindArrow] = []
    ) {
        self.lines = lines
        self.markers = markers
        self.bounds = bounds
        self.legend = legend
        self.hasNoValueEdges = hasNoValueEdges
        self.hasMatchedValues = hasMatchedValues
        self.windArrows = windArrows
    }
}
