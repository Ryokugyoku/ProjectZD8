import SwiftUI

/// 利用可能な横幅に収まる要素を横に並べ、溢れた要素を次の行へ自動折り返しする汎用レイアウトです。
struct DesignFlowLayout: Layout {
    /// 同一行内の要素間水平スペース（pt）です。
    let horizontalSpacing: CGFloat
    /// 行間の垂直スペース（pt）です。
    let verticalSpacing: CGFloat
    /// 各行内での垂直方向の位置揃えです（`.top` / `.center` / `.bottom` に対応し、それ以外は `.center` として扱います）。
    let alignment: VerticalAlignment

    /// 折り返しレイアウトを生成します。
    ///
    /// 責務: 水平・垂直の間隔と行内垂直揃えを保持します。
    /// - Parameters:
    ///   - horizontalSpacing: 同一行内の要素間スペース（pt）。既定値は `DesignSpacingTokens.sm`。
    ///   - verticalSpacing: 行間の垂直スペース（pt）。既定値は `DesignSpacingTokens.xs`。
    ///   - alignment: 各行内での垂直方向の位置揃え（`.top` / `.center` / `.bottom`）。既定値は `.center`。
    init(
        horizontalSpacing: CGFloat = DesignSpacingTokens.sm,
        verticalSpacing: CGFloat = DesignSpacingTokens.xs,
        alignment: VerticalAlignment = .center
    ) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
        self.alignment = alignment
    }

    /// 提案されたサイズに対してこのレイアウトが必要とする全体サイズを返します。
    ///
    /// 責務: サブビュー群の計測サイズと提案幅から折り返し後の全体サイズを算出します。
    /// - Parameters:
    ///   - proposal: 親ビューからのサイズ提案。
    ///   - subviews: 配置対象のサブビュー群。
    ///   - cache: レイアウトキャッシュ（未使用）。
    /// - Returns: 配置全体に必要なサイズ。
    nonisolated func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        arrangement(for: subviews, proposal: proposal).totalSize
    }

    /// 指定された矩形領域内に各サブビューを折り返し配置します。
    ///
    /// 責務: `sizeThatFits` と同一の提案幅・配置計算結果を用いてサブビュー群を配置します。
    /// - Parameters:
    ///   - bounds: 割り当てられた配置領域。
    ///   - proposal: 親ビューからのサイズ提案。
    ///   - subviews: 配置対象のサブビュー群。
    ///   - cache: レイアウトキャッシュ（未使用）。
    nonisolated func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        let layoutArrangement = arrangement(for: subviews, proposal: proposal)
        for (subview, frame) in zip(subviews, layoutArrangement.frames) {
            let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            subview.place(
                at: origin,
                anchor: .topLeading,
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    /// `sizeThatFits` と `placeSubviews` で共有する折り返し配置結果を算出します。
    ///
    /// 責務: 計測と折り返し判定に同一の `proposal.width` を用い、ピクセル丸め等による再折り返しを防ぎます。
    /// - Parameters:
    ///   - subviews: 配置対象のサブビュー群。
    ///   - proposal: 親ビューからのサイズ提案。
    /// - Returns: 算出済みの全体サイズおよび配置矩形一覧。
    private nonisolated func arrangement(
        for subviews: Subviews,
        proposal: ProposedViewSize
    ) -> DesignFlowLayoutCalculator.Arrangement {
        guard !subviews.isEmpty else { return .empty }
        let sizes = measuredSizes(for: subviews, proposal: proposal)
        return calculator.arrange(sizes: sizes, maxWidth: proposal.width)
    }

    /// 純粋座標計算用の計算器を生成します。
    private nonisolated var calculator: DesignFlowLayoutCalculator {
        DesignFlowLayoutCalculator(
            horizontalSpacing: horizontalSpacing,
            verticalSpacing: verticalSpacing,
            lineAlignment: lineAlignment
        )
    }

    /// `VerticalAlignment` を純粋計算用の `LineAlignment` へ変換します。
    private nonisolated var lineAlignment: DesignFlowLayoutCalculator.LineAlignment {
        switch alignment {
        case .top:
            .top
        case .bottom:
            .bottom
        default:
            .center
        }
    }

    /// 親の提案幅を上限として各サブビューの理想サイズを計測します。
    ///
    /// 責務: 有限な提案幅が与えられた場合はその幅を上限とし、各サブビューが折り返し可能なサイズを計測します。
    /// - Parameters:
    ///   - subviews: 計測対象のサブビュー群。
    ///   - proposal: 親ビューからのサイズ提案。
    /// - Returns: 各サブビューの計測サイズ一覧。
    private nonisolated func measuredSizes(for subviews: Subviews, proposal: ProposedViewSize) -> [CGSize] {
        let maxChildWidth = proposal.width.flatMap { $0.isFinite ? $0 : nil }
        let childProposal = ProposedViewSize(width: maxChildWidth, height: nil)
        return subviews.map { $0.sizeThatFits(childProposal) }
    }
}
