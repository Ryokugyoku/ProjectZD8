import SwiftUI

/// 操作層（Control Layer）と情報層（Content Layer）を明確に分離して表現するサーフェススタイルです。
///
/// iOS 26 / macOS 26 の Liquid Glass は操作層（`controlGlass`）にのみ限定適用し、
/// データ・リストを表示する情報層（`contentCard` / `contentGrouped`）はシステム背景と 1pt 区切り線で構成します。
nonisolated struct DesignSurfaceStyle: Hashable, Sendable {
    /// サーフェスが属するデザイン階層です。
    nonisolated enum Layer: Hashable, Sendable {
        /// 操作部品向けの Control Layer です。
        case control
        /// データ表示向けの Content Layer です。
        case content
    }

    /// 内部表現用のサーフェス種別です。
    nonisolated private enum Variant: Hashable, Sendable {
        case controlGlass(cornerRadius: CGFloat, isInteractive: Bool, tint: Color?)
        case contentCard(cornerRadius: CGFloat)
        case contentGrouped(cornerRadius: CGFloat)
    }

    /// 選択されたサーフェス種別です。
    private let variant: Variant

    /// 既定パラメータの Liquid Glass 操作層スタイルです。
    nonisolated static let controlGlass = DesignSurfaceStyle.controlGlass()
    /// 既定パラメータの情報カードスタイルです。
    nonisolated static let contentCard = DesignSurfaceStyle.contentCard()
    /// 既定パラメータのグループ化セクションスタイルです。
    nonisolated static let contentGrouped = DesignSurfaceStyle.contentGrouped()

    /// サーフェスが属するデザイン階層を返します。
    nonisolated var layer: Layer {
        switch variant {
        case .controlGlass: .control
        case .contentCard, .contentGrouped: .content
        }
    }

    /// サーフェスの角丸半径（pt）を返します。
    nonisolated var cornerRadius: CGFloat {
        switch variant {
        case .controlGlass(let radius, _, _),
             .contentCard(let radius),
             .contentGrouped(let radius):
            radius
        }
    }

    /// 操作層（Liquid Glass）でインタラクティブ応答が有効かどうかを返します。
    nonisolated var isInteractive: Bool {
        switch variant {
        case .controlGlass(_, let isInteractive, _): isInteractive
        case .contentCard, .contentGrouped: false
        }
    }

    /// 操作層（Liquid Glass）に適用されるティントカラーを返します。
    nonisolated var tint: Color? {
        switch variant {
        case .controlGlass(_, _, let tint): tint
        case .contentCard, .contentGrouped: nil
        }
    }

    /// 操作層（Control Layer）向けの Liquid Glass サーフェスを生成します。
    ///
    /// 責務: iOS 26 / macOS 26 の `.glassEffect` 向けパラメータを保持したスタイルを構築します。
    /// - Parameters:
    ///   - cornerRadius: 角丸半径（pt）。`DesignRadiusTokens.capsule` 以上でカプセル形状になります。
    ///   - isInteractive: 操作時のガラスフィードバックを有効にするかどうか。
    ///   - tint: 強調表示用のティントカラー。不要時は `nil`。
    /// - Returns: Control Layer 用の `DesignSurfaceStyle`。
    nonisolated static func controlGlass(
        cornerRadius: CGFloat = DesignRadiusTokens.glassPill,
        isInteractive: Bool = true,
        tint: Color? = nil
    ) -> DesignSurfaceStyle {
        DesignSurfaceStyle(variant: .controlGlass(cornerRadius: cornerRadius, isInteractive: isInteractive, tint: tint))
    }

    /// 情報層（Content Layer）のカード表示向けサーフェスを生成します。
    ///
    /// 責務: 浮き上がったシステム背景と 1pt 区切り線によるカードスタイルを構築します。
    /// - Parameter cornerRadius: カードの角丸半径（pt）。既定値は `DesignRadiusTokens.md` です。
    /// - Returns: Content Layer カード用の `DesignSurfaceStyle`。
    nonisolated static func contentCard(cornerRadius: CGFloat = DesignRadiusTokens.md) -> DesignSurfaceStyle {
        DesignSurfaceStyle(variant: .contentCard(cornerRadius: cornerRadius))
    }

    /// 情報層（Content Layer）のグループ化セクション向けサーフェスを生成します。
    ///
    /// 責務: グループ背景と 1pt の控えめな区切り線によるセクションスタイルを構築します。
    /// - Parameter cornerRadius: セクションの角丸半径（pt）。既定値は `DesignRadiusTokens.lg` です。
    /// - Returns: Content Layer グループ用の `DesignSurfaceStyle`。
    nonisolated static func contentGrouped(cornerRadius: CGFloat = DesignRadiusTokens.lg) -> DesignSurfaceStyle {
        DesignSurfaceStyle(variant: .contentGrouped(cornerRadius: cornerRadius))
    }

    /// サーフェスが情報カードかグループセクションかを判定する内部用背景色です。
    fileprivate var contentBackgroundColor: Color {
        switch variant {
        case .contentCard: DesignColorTokens.backgroundElevated
        case .contentGrouped, .controlGlass: DesignColorTokens.backgroundGrouped
        }
    }

    /// 情報層の 1pt 枠線に用いる区切り線色です。
    fileprivate var contentBorderColor: Color {
        switch variant {
        case .contentCard: DesignColorTokens.separator
        case .contentGrouped, .controlGlass: DesignColorTokens.separatorSubtle
        }
    }
}

/// `DesignSurfaceStyle` を View へ適用する内部モディファイアです。
private struct DesignSurfaceModifier: ViewModifier {
    /// 適用するサーフェススタイルです。
    let style: DesignSurfaceStyle

    /// スタイル種別に応じて Control Layer または Content Layer の装飾を適用します。
    ///
    /// 責務: 操作層には Liquid Glass、情報層にはシステム背景と 1pt 区切り線を排他的に適用します。
    /// - Parameter content: 装飾対象の View。
    /// - Returns: サーフェス装飾を適用した View。
    func body(content: Content) -> some View {
        switch style.layer {
        case .control:
            controlGlassBody(content)
        case .content:
            contentLayerBody(content)
        }
    }

    /// Control Layer 用の Liquid Glass 効果を適用します。
    ///
    /// 責務: ティント・インタラクティブ設定とカプセル／角丸形状で `.glassEffect` を付与します。
    /// - Parameter content: 装飾対象の View。
    /// - Returns: Liquid Glass を適用した View。
    @ViewBuilder
    private func controlGlassBody(_ content: Content) -> some View {
        let baseGlass = Glass.regular.tint(style.tint).interactive(style.isInteractive)
        if style.cornerRadius >= DesignRadiusTokens.capsule {
            content.glassEffect(baseGlass, in: Capsule(style: DesignRadiusTokens.cornerStyle))
        } else {
            content.glassEffect(baseGlass, in: DesignRadiusTokens.shape(style.cornerRadius))
        }
    }

    /// Content Layer 用のシステム背景と 1pt 区切り線を適用します。
    ///
    /// 責務: システム背景色・連続角丸クリップ・1pt 境界線オーバーレイを付与します。
    /// - Parameter content: 装飾対象の View。
    /// - Returns: Content Layer 装飾を適用した View。
    private func contentLayerBody(_ content: Content) -> some View {
        let shape = DesignRadiusTokens.shape(style.cornerRadius)
        return content
            .background(style.contentBackgroundColor, in: shape)
            .overlay {
                shape.strokeBorder(style.contentBorderColor, lineWidth: 1)
            }
            .clipShape(shape)
    }
}

extension View {
    /// 操作層（Liquid Glass）または情報層（システム背景＋1pt 区切り線）のサーフェススタイルを適用します。
    ///
    /// 責務: `DesignSurfaceStyle` に従い Control Layer / Content Layer の装飾を View へ接続します。
    /// - Parameter style: 適用する `DesignSurfaceStyle`。
    /// - Returns: サーフェススタイルが適用された View。
    func designSurface(_ style: DesignSurfaceStyle) -> some View {
        modifier(DesignSurfaceModifier(style: style))
    }
}
