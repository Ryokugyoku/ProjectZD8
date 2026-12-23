import SwiftUI

/// プリミティブ数値配列を描画する汎用ミニスパークライン部品です。
///
/// 2 点未満・NaN/無限大・定数配列でもゼロ除算せず安全に描画します。
struct DesignSparklineChart: View {
    /// 描画対象の時系列数値配列です。
    let values: [Double]
    /// 折れ線および塗りつぶしのアクセントカラーです。
    let accentColor: Color
    /// 折れ線の太さ（pt）です。
    let lineWidth: CGFloat
    /// 描画エリアの高さ（pt）です。
    let height: CGFloat
    /// 折れ線下部のグラデーション塗りつぶしを表示するかどうかです。
    let showsAreaFill: Bool
    /// 任意の水平基準線の値です。`nil` または非有限値時は省略されます。
    let referenceLine: Double?

    /// ミニスパークラインを初期化します。
    ///
    /// 責務: 描画対象配列・配色・線幅・高さ・領域塗りつぶし有無・基準線を保持します。
    init(
        values: [Double],
        accentColor: Color,
        lineWidth: CGFloat = 1.8,
        height: CGFloat = 32,
        showsAreaFill: Bool = true,
        referenceLine: Double? = nil
    ) {
        self.values = values
        self.accentColor = accentColor
        self.lineWidth = lineWidth
        self.height = height
        self.showsAreaFill = showsAreaFill
        self.referenceLine = referenceLine
    }

    /// 有限値のみへフィルタした描画用配列です。
    private var finiteValues: [Double] {
        values.filter(\.isFinite)
    }

    /// 有効な有限値である場合の基準線値です。
    private var finiteReferenceLine: Double? {
        guard let referenceLine, referenceLine.isFinite else { return nil }
        return referenceLine
    }

    /// スパークラインを `Canvas` 上に描画します。
    ///
    /// 責務: 基準線・単一点・複数点の折れ線および任意の塗りつぶしを安全に描画します。
    var body: some View {
        Canvas { context, size in
            guard size.width > 0, size.height > 0 else { return }
            let safeWidth = max(0.5, lineWidth)
            let inset = safeWidth / 2 + 1
            let drawRect = CGRect(
                x: inset,
                y: inset,
                width: max(1, size.width - inset * 2),
                height: max(1, size.height - inset * 2)
            )
            let samples = finiteValues
            let reference = finiteReferenceLine
            guard let bounds = computeBounds(samples: samples, reference: reference) else { return }

            if let reference {
                drawReferenceLine(context: &context, rect: drawRect, value: reference, bounds: bounds)
            }
            drawSamples(context: &context, rect: drawRect, samples: samples, bounds: bounds, strokeWidth: safeWidth)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    /// 有効サンプルと基準線から最小値・最大値の組を求めます。
    ///
    /// 責務: 描画レンジ算出用の境界値を提供し、空配列時は `nil` を返します。
    private func computeBounds(samples: [Double], reference: Double?) -> (min: Double, max: Double)? {
        var combined = samples
        if let reference {
            combined.append(reference)
        }
        guard let minVal = combined.min(), let maxVal = combined.max() else {
            return nil
        }
        return (minVal, maxVal)
    }

    /// 指定値が描画矩形上で占める Y 座標を計算します。
    ///
    /// 責務: 定数配列（値幅ゼロ）時は矩形中央 Y 座標を返し、ゼロ除算を防止します。
    private func yPosition(for value: Double, in rect: CGRect, bounds: (min: Double, max: Double)) -> CGFloat {
        let span = bounds.max - bounds.min
        guard span > 1e-9 else { return rect.midY }
        let ratio = (value - bounds.min) / span
        return rect.minY + rect.height * CGFloat(1 - ratio)
    }

    /// 水平基準線を破線で描画します。
    ///
    /// 責務: 参考しきい値等を示す控えめな水平破線を背景へ描画します。
    private func drawReferenceLine(
        context: inout GraphicsContext,
        rect: CGRect,
        value: Double,
        bounds: (min: Double, max: Double)
    ) {
        let y = yPosition(for: value, in: rect, bounds: bounds)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: y))
        path.addLine(to: CGPoint(x: rect.maxX, y: y))
        context.stroke(
            path,
            with: .color(DesignColorTokens.textTertiary.opacity(0.6)),
            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
        )
    }

    /// サンプル点数に応じて安全に点または折れ線と塗りつぶしを描画します。
    ///
    /// 責務: 0 点はスキップ、1 点は中央ドット、2 点以上は折れ線および任意のグラデーション面を描画します。
    private func drawSamples(
        context: inout GraphicsContext,
        rect: CGRect,
        samples: [Double],
        bounds: (min: Double, max: Double),
        strokeWidth: CGFloat
    ) {
        guard !samples.isEmpty else { return }
        if samples.count == 1 {
            let y = yPosition(for: samples[0], in: rect, bounds: bounds)
            let radius = max(2, strokeWidth * 1.4)
            let dotRect = CGRect(x: rect.midX - radius, y: y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: dotRect), with: .color(accentColor))
            return
        }

        let points = buildPoints(samples: samples, rect: rect, bounds: bounds)
        var linePath = Path()
        linePath.move(to: points[0])
        for point in points.dropFirst() {
            linePath.addLine(to: point)
        }

        if showsAreaFill, let lastPoint = points.last {
            var areaPath = linePath
            areaPath.addLine(to: CGPoint(x: lastPoint.x, y: rect.maxY))
            areaPath.addLine(to: CGPoint(x: points[0].x, y: rect.maxY))
            areaPath.closeSubpath()
            context.fill(
                areaPath,
                with: .linearGradient(
                    Gradient(colors: [accentColor.opacity(0.24), accentColor.opacity(0.02)]),
                    startPoint: CGPoint(x: rect.midX, y: rect.minY),
                    endPoint: CGPoint(x: rect.midX, y: rect.maxY)
                )
            )
        }

        context.stroke(
            linePath,
            with: .color(accentColor),
            style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round)
        )
    }

    /// 2 点以上のサンプル配列を `Canvas` 上の座標列へ変換します。
    ///
    /// 責務: 等間隔 X 座標と正規化 Y 座標のペアを生成します。
    private func buildPoints(
        samples: [Double],
        rect: CGRect,
        bounds: (min: Double, max: Double)
    ) -> [CGPoint] {
        let countMinusOne = CGFloat(samples.count - 1)
        return samples.enumerated().map { index, value in
            let x = rect.minX + rect.width * CGFloat(index) / countMinusOne
            let y = yPosition(for: value, in: rect, bounds: bounds)
            return CGPoint(x: x, y: y)
        }
    }
}
