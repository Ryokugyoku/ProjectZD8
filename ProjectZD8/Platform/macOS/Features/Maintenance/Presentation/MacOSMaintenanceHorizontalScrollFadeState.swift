#if os(macOS)
import CoreGraphics

/// macOS の横スクロール領域における左右端フェード表示状態とグラデーション位置を算出します。
struct MacOSMaintenanceHorizontalScrollFadeState: Equatable, Sendable {
    /// グラデーションマスクの 1 ストップ位置と不透明度を表します。
    struct StopSpec: Equatable, Sendable {
        /// グラデーション軸上の正規化位置（`0.0...1.0`）です。
        let location: CGFloat
        /// マスクの不透明度（`0.0...1.0`）です。
        let opacity: Double
    }

    /// フェード計算の標準許容誤差（pt）です。
    static let defaultTolerance: CGFloat = 1
    /// 片側フェード幅が可視幅に対して占める最大比率です。
    static let maxFadeRatio: CGFloat = 0.45

    /// 左右いずれの端にもフェードを掛けない状態です。
    static let none = MacOSMaintenanceHorizontalScrollFadeState(
        showsLeadingFade: false,
        showsTrailingFade: false,
        stops: [
            StopSpec(location: 0, opacity: 1),
            StopSpec(location: 1, opacity: 1)
        ]
    )

    /// 左端（先頭側）にフェードを表示するかを示します。
    let showsLeadingFade: Bool
    /// 右端（末尾側）にフェードを表示するかを示します。
    let showsTrailingFade: Bool
    /// `LinearGradient` へ渡す正規化ストップ定義の配列です。
    let stops: [StopSpec]

    /// スクロール幾何値から左右端フェード状態とマスク用ストップ配列を解決します。
    ///
    /// 責務: 可視幅・総幅・現在オフセット・許容誤差を評価し、端未到達側のみへ安全なフェード比率を適用した状態を返します。
    /// - Parameters:
    ///   - offsetX: コンテンツ左端からの水平スクロール量（pt）。
    ///   - visibleWidth: スクロール領域の可視幅（pt）。
    ///   - contentWidth: スクロールコンテンツ全体の幅（pt）。
    ///   - fadeWidth: 片側フェードの幅（pt）。
    ///   - tolerance: 端到達とみなす許容誤差（pt）。既定値は `1` です。
    /// - Returns: 解決されたフェード状態。
    static func resolve(
        offsetX: CGFloat,
        visibleWidth: CGFloat,
        contentWidth: CGFloat,
        fadeWidth: CGFloat,
        tolerance: CGFloat = defaultTolerance
    ) -> MacOSMaintenanceHorizontalScrollFadeState {
        guard isValidInput(
            offsetX: offsetX,
            visibleWidth: visibleWidth,
            contentWidth: contentWidth,
            fadeWidth: fadeWidth,
            tolerance: tolerance
        ), contentWidth > visibleWidth + tolerance else {
            return .none
        }

        let showsLeadingFade = offsetX > tolerance
        let showsTrailingFade = (offsetX + visibleWidth) < (contentWidth - tolerance)
        guard showsLeadingFade || showsTrailingFade else {
            return .none
        }

        let ratio = min(fadeWidth / visibleWidth, maxFadeRatio)
        let stops = makeStops(
            showsLeadingFade: showsLeadingFade,
            showsTrailingFade: showsTrailingFade,
            ratio: ratio
        )
        return MacOSMaintenanceHorizontalScrollFadeState(
            showsLeadingFade: showsLeadingFade,
            showsTrailingFade: showsTrailingFade,
            stops: stops
        )
    }

    /// 入力値がすべて有限かつ計算可能な範囲に収まっているかを検証します。
    ///
    /// 責務: `NaN` や無限大・非正の幅・負の許容誤差による不正なフェード計算を防ぎます。
    private static func isValidInput(
        offsetX: CGFloat,
        visibleWidth: CGFloat,
        contentWidth: CGFloat,
        fadeWidth: CGFloat,
        tolerance: CGFloat
    ) -> Bool {
        [offsetX, visibleWidth, contentWidth, fadeWidth, tolerance].allSatisfy(\.isFinite)
            && [visibleWidth, contentWidth, fadeWidth].allSatisfy { $0 > 0 }
            && tolerance >= 0
    }

    /// 表示すべき左右フェードの組み合わせに応じたストップ配列を生成します。
    ///
    /// 責務: 位置 `0.0...1.0` の単調非減少性を保った `StopSpec` 配列を組み立てます。
    private static func makeStops(
        showsLeadingFade: Bool,
        showsTrailingFade: Bool,
        ratio: CGFloat
    ) -> [StopSpec] {
        var stops: [StopSpec] = []
        if showsLeadingFade {
            stops.append(StopSpec(location: 0, opacity: 0))
            stops.append(StopSpec(location: ratio, opacity: 1))
        } else {
            stops.append(StopSpec(location: 0, opacity: 1))
        }
        if showsTrailingFade {
            stops.append(StopSpec(location: 1 - ratio, opacity: 1))
            stops.append(StopSpec(location: 1, opacity: 0))
        } else {
            stops.append(StopSpec(location: 1, opacity: 1))
        }
        return stops
    }
}
#endif
