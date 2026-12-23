import SwiftUI

/// SwiftUI `Canvas` でリングおよびアークを描画する汎用円形ゲージ部品です。
///
/// 特定の機能ドメイン知識を持たず、0.0〜1.0 に正規化した進捗値・中央数値・配色だけを描画します。
/// Reduce Motion 設定が有効な場合は進捗変化時のアニメーションを自動的に無効化します。
struct DesignCircularGaugeCanvas: View {
    /// 進捗値（内部で `0.0...1.0` にクランプされます）。
    let progress: Double
    /// 中央に表示する主な値文字列です（等幅数字で表示されます）。
    let centerText: String
    /// 中央値の直下に表示する任意の補助ラベルです。`nil` 時は省略されます。
    let subtitleText: String?
    /// 進捗アークのアクセントカラーです。
    let accentColor: Color
    /// 背景トラック円弧のカラーです。
    let trackColor: Color
    /// 円弧の線幅（pt）です。
    let lineWidth: CGFloat
    /// ゲージ全体の直径（pt）です。
    let diameter: CGFloat
    /// アーク描画の開始角度です。
    let startAngle: Angle

    /// アクセシビリティの「視差効果を減らす」設定です。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 汎用円形ゲージを生成します。
    ///
    /// 責務: 進捗値・中央表示テキスト・配色・寸法・開始角度を保持します。
    init(
        progress: Double,
        centerText: String,
        subtitleText: String? = nil,
        accentColor: Color,
        trackColor: Color = DesignColorTokens.separatorSubtle,
        lineWidth: CGFloat = 10,
        diameter: CGFloat = 108,
        startAngle: Angle = .degrees(-90)
    ) {
        self.progress = progress
        self.centerText = centerText
        self.subtitleText = subtitleText
        self.accentColor = accentColor
        self.trackColor = trackColor
        self.lineWidth = lineWidth
        self.diameter = diameter
        self.startAngle = startAngle
    }

    /// 有限値かつ `0.0...1.0` の範囲へ安全にクランプした進捗値です。
    private var clampedProgress: Double {
        guard progress.isFinite else { return 0 }
        return min(max(progress, 0), 1)
    }

    /// 中央テキストの直径に応じたフォントです。
    private var centerFont: Font {
        diameter >= 100
            ? DesignTypographyTokens.sectionTitle.weight(.bold)
            : DesignTypographyTokens.cardTitle
    }

    /// トラック円弧・進捗アーク・中央等幅テキストを重ねて描画します。
    ///
    /// 責務: Reduce Motion 設定に配慮しつつ、円形ゲージと VoiceOver 情報を構成します。
    var body: some View {
        ZStack {
            DesignCircularGaugeArcCanvas(
                progress: clampedProgress,
                accentColor: accentColor,
                trackColor: trackColor,
                lineWidth: lineWidth,
                startAngle: startAngle
            )
            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: clampedProgress)

            centerLabelStack
                .padding(.horizontal, max(0, lineWidth) + DesignSpacingTokens.xs)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabelText)
        .accessibilityValue(Text(verbatim: centerText))
    }

    /// 中央に配置する主値と補助テキストの縦積み表示です。
    private var centerLabelStack: some View {
        VStack(spacing: 2) {
            Text(verbatim: centerText)
                .designNumericFont(centerFont)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let subtitleText, !subtitleText.isEmpty {
                Text(verbatim: subtitleText)
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
    }

    /// VoiceOver 向けのラベルテキストです。
    private var accessibilityLabelText: Text {
        if let subtitleText, !subtitleText.isEmpty {
            return Text(verbatim: subtitleText)
        }
        return Text(verbatim: centerText)
    }
}

/// 進捗値の補間アニメーションに対応した内部 `Canvas` 描画ビューです。
private struct DesignCircularGaugeArcCanvas: View, Animatable {
    /// 描画対象の進捗値（`0.0...1.0`）です。
    var progress: Double
    /// 進捗アークのアクセントカラーです。
    let accentColor: Color
    /// トラック円弧のカラーです。
    let trackColor: Color
    /// 円弧の線幅（pt）です。
    let lineWidth: CGFloat
    /// アーク描画の開始角度です。
    let startAngle: Angle

    /// SwiftUI アニメーション補間対象のプロパティです。
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    /// 背景トラックと進捗アークを `Canvas` 上に描画します。
    ///
    /// 責務: 直径と線幅から安全な半径を求め、ゼロ幅にならない範囲でトラックと進捗円弧を描きます。
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            guard side > 0 else { return }
            let safeWidth = max(1, min(lineWidth, side * 0.45))
            let radius = max(0, (side - safeWidth) / 2)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)

            var trackPath = Path()
            trackPath.addArc(
                center: center,
                radius: radius,
                startAngle: .zero,
                endAngle: .degrees(360),
                clockwise: false
            )
            context.stroke(
                trackPath,
                with: .color(trackColor),
                style: StrokeStyle(lineWidth: safeWidth, lineCap: .round)
            )

            let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
            guard clamped > 0 else { return }

            var arcPath = Path()
            arcPath.addArc(
                center: center,
                radius: radius,
                startAngle: startAngle,
                endAngle: startAngle + .degrees(360 * clamped),
                clockwise: false
            )
            context.stroke(
                arcPath,
                with: .color(accentColor),
                style: StrokeStyle(lineWidth: safeWidth, lineCap: .round)
            )
        }
    }
}
