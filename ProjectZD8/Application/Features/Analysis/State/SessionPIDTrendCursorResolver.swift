import Foundation

/// 推移チャートで選択した時刻に対する最近傍観測点を二分探索で求める純粋型です。
nonisolated struct SessionPIDTrendCursorResolver: Sendable {
    /// 選択時刻に対応付けられた観測点の読み出し結果です。
    struct Cursor: Equatable, Sendable {
        /// 選択時刻に最も近い観測点です。
        let point: SessionPIDSeries.Point

        /// 観測点の時刻です。
        var observedAt: Date { point.observedAt }
        /// 観測点の数値です。
        var value: Double { point.value }
    }

    /// カーソル解決器を生成します。
    ///
    /// 責務: 状態を持たない二分探索ベースのカーソル解決器を構築します。
    init() {}

    /// 指定系列から選択時刻に最も近い観測点のカーソルを返します。
    ///
    /// 責務: 時刻未選択や空系列は `nil` とし、有効時刻に対して最近傍観測点を `Cursor` で返します。
    /// - Parameters:
    ///   - date: チャート上で選択された時刻。
    ///   - series: 観測点を持つ PID 系列。
    /// - Returns: 最近傍の観測点カーソル。該当点がなければ `nil`。
    func resolve(at date: Date?, in series: SessionPIDSeries) -> Cursor? {
        nearestPoint(to: date, in: series.points).map(Cursor.init)
    }

    /// 観測時刻の昇順配列から指定時刻に最も近い観測点を二分探索で返します。
    ///
    /// 責務: 前後の候補点の時刻差を比較し、最小差（等距離時は先の点）を返します。
    /// - Parameters:
    ///   - date: 検索する基準時刻。
    ///   - points: `observedAt` 昇順の観測点配列。
    /// - Returns: 最近傍の観測点。時刻が `nil` または配列が空なら `nil`。
    func nearestPoint(to date: Date?, in points: [SessionPIDSeries.Point]) -> SessionPIDSeries.Point? {
        guard let date, !points.isEmpty else { return nil }
        let upper = firstIndex(notBefore: date, in: points)
        if upper == 0 { return points[0] }
        if upper == points.count { return points[points.count - 1] }
        let previous = points[upper - 1]
        let next = points[upper]
        let previousGap = abs(previous.observedAt.timeIntervalSince(date))
        let nextGap = abs(next.observedAt.timeIntervalSince(date))
        return previousGap <= nextGap ? previous : next
    }

    /// 基準時刻以降の最初の要素インデックスを二分探索で求めます。
    ///
    /// 責務: 昇順配列の境界位置を対数時間で特定します。
    /// - Parameters:
    ///   - date: 検索する基準時刻。
    ///   - points: `observedAt` 昇順の観測点配列。
    /// - Returns: `observedAt >= date` となる最小インデックス。すべて前なら `points.count`。
    private func firstIndex(notBefore date: Date, in points: [SessionPIDSeries.Point]) -> Int {
        var low = 0
        var high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].observedAt < date {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
