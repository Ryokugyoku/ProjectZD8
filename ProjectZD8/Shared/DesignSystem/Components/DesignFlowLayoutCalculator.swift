import CoreGraphics

/// 可変個数の矩形要素を折り返し配置するための純粋な座標計算ロジックです。
///
/// SwiftUI へ依存せず `CoreGraphics` のみで動作するため、単体テストで境界値を直接検証できます。
nonisolated struct DesignFlowLayoutCalculator: Equatable, Sendable {
    /// 行内の垂直方向の位置揃えです。
    enum LineAlignment: Equatable, Sendable {
        /// 行の上端に揃えます。
        case top
        /// 行の中央に揃えます。
        case center
        /// 行の下端に揃えます。
        case bottom
    }

    /// 折り返し計算の結果（全体サイズと各要素の配置矩形）です。
    struct Arrangement: Equatable, Sendable {
        /// 空配列入力時に返す空の配置結果です。
        static let empty = Arrangement(totalSize: .zero, frames: [])

        /// 配置全体を包含する外接サイズです。
        let totalSize: CGSize
        /// 入力順に対応する各要素の配置矩形です。
        let frames: [CGRect]
    }

    /// 1行分の要素群と集計寸法を保持する内部モデルです。
    private struct Row {
        var itemSizes: [CGSize]
        var width: CGFloat
        var height: CGFloat
    }

    /// 同一行内の要素間水平スペース（pt）です。
    let horizontalSpacing: CGFloat
    /// 行間の垂直スペース（pt）です。
    let verticalSpacing: CGFloat
    /// 各行内での垂直方向の位置揃えです。
    let lineAlignment: LineAlignment

    /// 折り返し配置計算器を生成します。
    ///
    /// 責務: 間隔値の負値・非有限値を 0 に正規化し、行内位置揃えと合わせて保持します。
    /// - Parameters:
    ///   - horizontalSpacing: 同一行内の要素間スペース（pt）。
    ///   - verticalSpacing: 行間の垂直スペース（pt）。
    ///   - lineAlignment: 各行内での垂直方向の位置揃え。
    init(
        horizontalSpacing: CGFloat = 0,
        verticalSpacing: CGFloat = 0,
        lineAlignment: LineAlignment = .center
    ) {
        self.horizontalSpacing = Self.sanitizedNonNegative(horizontalSpacing)
        self.verticalSpacing = Self.sanitizedNonNegative(verticalSpacing)
        self.lineAlignment = lineAlignment
    }

    /// 指定された要素サイズ配列と最大幅から折り返し配置を計算します。
    ///
    /// 責務: 各要素の理想サイズを最大幅で自動折り返しし、全体サイズと各要素の `CGRect` 配列を算出します。
    /// - Parameters:
    ///   - sizes: 配置する各要素のサイズ一覧。
    ///   - maxWidth: 折り返し基準となる最大幅（pt）。`nil` または正の無限大の場合は 1 行に配置します。
    /// - Returns: 全体サイズと入力順に対応する配置矩形一覧。
    func arrange(sizes: [CGSize], maxWidth: CGFloat?) -> Arrangement {
        guard !sizes.isEmpty else { return .empty }
        let normalizedSizes = sizes.map(Self.sanitizedSize)
        let normalizedMaxWidth = Self.sanitizedMaxWidth(maxWidth)
        let rows = buildRows(from: normalizedSizes, maxWidth: normalizedMaxWidth)
        return buildArrangement(from: rows)
    }

    /// 要素サイズ配列を行単位の配列へ分割します。
    ///
    /// 責務: 最大幅を超えない範囲で要素を同一行へまとめ、超過時は新しい行へ折り返します。
    /// - Parameters:
    ///   - sizes: 正規化済みの要素サイズ配列。
    ///   - maxWidth: 正規化済みの最大幅（`nil` は無制限）。
    /// - Returns: 確定した行一覧。
    private func buildRows(from sizes: [CGSize], maxWidth: CGFloat?) -> [Row] {
        var rows: [Row] = []
        var currentSizes: [CGSize] = []
        var currentWidth: CGFloat = 0
        var currentHeight: CGFloat = 0

        for size in sizes {
            if canAppend(
                itemWidth: size.width,
                toCurrentWidth: currentWidth,
                itemCountInRow: currentSizes.count,
                maxWidth: maxWidth
            ) {
                let prefixSpacing = currentSizes.isEmpty ? 0 : horizontalSpacing
                currentSizes.append(size)
                currentWidth += prefixSpacing + size.width
                currentHeight = max(currentHeight, size.height)
            } else {
                rows.append(Row(itemSizes: currentSizes, width: currentWidth, height: currentHeight))
                currentSizes = [size]
                currentWidth = size.width
                currentHeight = size.height
            }
        }

        if !currentSizes.isEmpty {
            rows.append(Row(itemSizes: currentSizes, width: currentWidth, height: currentHeight))
        }
        return rows
    }

    /// 現在の行へ次の要素を追加できるかを判定します。
    ///
    /// 責務: 空行または幅無制限なら追加を許可し、有限幅時は間隔込みの合計幅が上限以内かを判定します。
    /// - Parameters:
    ///   - itemWidth: 追加候補要素の幅。
    ///   - currentWidth: 現在の行の累積幅。
    ///   - itemCountInRow: 現在の行に既に入っている要素数。
    ///   - maxWidth: 最大幅（`nil` は無制限）。
    /// - Returns: 同一行へ追加可能であれば `true`。
    private func canAppend(
        itemWidth: CGFloat,
        toCurrentWidth currentWidth: CGFloat,
        itemCountInRow: Int,
        maxWidth: CGFloat?
    ) -> Bool {
        guard itemCountInRow > 0 else { return true }
        guard let maxWidth else { return true }
        guard maxWidth > 0 else { return false }
        return currentWidth + horizontalSpacing + itemWidth <= maxWidth
    }

    /// 分割済みの行一覧から各要素の矩形と全体サイズを構築します。
    ///
    /// 責務: 行ごとの Y 座標と行内の X 座標・垂直揃えを計算し、`Arrangement` を生成します。
    /// - Parameter rows: 分割済みの行一覧。
    /// - Returns: 全体サイズと配置矩形一覧。
    private func buildArrangement(from rows: [Row]) -> Arrangement {
        var frames: [CGRect] = []
        var maxRowWidth: CGFloat = 0
        var currentY: CGFloat = 0

        for (rowIndex, row) in rows.enumerated() {
            if rowIndex > 0 {
                currentY += verticalSpacing
            }
            var currentX: CGFloat = 0
            for (itemIndex, itemSize) in row.itemSizes.enumerated() {
                if itemIndex > 0 {
                    currentX += horizontalSpacing
                }
                let itemY = currentY + verticalOffset(itemHeight: itemSize.height, rowHeight: row.height)
                frames.append(CGRect(origin: CGPoint(x: currentX, y: itemY), size: itemSize))
                currentX += itemSize.width
            }
            maxRowWidth = max(maxRowWidth, row.width)
            currentY += row.height
        }

        return Arrangement(
            totalSize: CGSize(width: maxRowWidth, height: currentY),
            frames: frames
        )
    }

    /// 行内での垂直位置揃えに応じた Y 方向オフセットを算出します。
    ///
    /// 責務: 要素高さと行高さの差分に対し、`lineAlignment` に従う Y オフセットを返します。
    /// - Parameters:
    ///   - itemHeight: 対象要素の高さ。
    ///   - rowHeight: 所属行の最大高さ。
    /// - Returns: 行上端からの Y オフセット（pt）。
    private func verticalOffset(itemHeight: CGFloat, rowHeight: CGFloat) -> CGFloat {
        let remainingHeight = max(0, rowHeight - itemHeight)
        switch lineAlignment {
        case .top:
            return 0
        case .center:
            return remainingHeight / 2
        case .bottom:
            return remainingHeight
        }
    }

    /// 負値および非有限値を 0 へ正規化します。
    ///
    /// 責務: `NaN`・無限大・負数を 0 にクランプし、安全な非負有限値を返します。
    /// - Parameter value: 正規化対象の数値。
    /// - Returns: 0 以上の有限値。
    private static func sanitizedNonNegative(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return 0 }
        return max(0, value)
    }

    /// 要素サイズの幅・高さを非負有限値へ正規化します。
    ///
    /// 責務: 負値や非有限値を含む `CGSize` を安全な非負サイズへ変換します。
    /// - Parameter size: 正規化対象のサイズ。
    /// - Returns: 幅・高さが 0 以上で有限の `CGSize`。
    private static func sanitizedSize(_ size: CGSize) -> CGSize {
        CGSize(
            width: sanitizedNonNegative(size.width),
            height: sanitizedNonNegative(size.height)
        )
    }

    /// 最大幅の指定値を折り返し計算用に正規化します。
    ///
    /// 責務: `nil` または正の無限大は無制限（`nil`）、`NaN` や負の無限大や 0 以下は 0 として扱います。
    /// - Parameter maxWidth: 入力された最大幅。
    /// - Returns: 無制限の場合は `nil`、有限幅の場合は 0 以上の `CGFloat`。
    private static func sanitizedMaxWidth(_ maxWidth: CGFloat?) -> CGFloat? {
        guard let maxWidth else { return nil }
        if maxWidth.isInfinite, maxWidth > 0 {
            return nil
        }
        guard maxWidth.isFinite else { return 0 }
        return max(0, maxWidth)
    }
}
