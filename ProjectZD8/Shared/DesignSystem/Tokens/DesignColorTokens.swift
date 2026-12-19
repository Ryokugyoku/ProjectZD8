import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Stitch Design System（RevTorque Insight — Apple HIG iOS 26 & macOS 26）に準拠した色トークン群です。
///
/// iOS / macOS 双方で Light / Dark の外観モードおよび高コントラスト設定に追従します。
nonisolated enum DesignColorTokens {
    /// アプリ全体のプライマリアクセントカラー（シアン）です。
    ///
    /// Light モードでは `#007DA6`、Dark モードでは `#05C7E6` として解決されます。
    nonisolated static let accentCyan = Color(
        AdaptiveColor(
            light: srgb(0x00, 0x7D, 0xA6),
            dark: srgb(0x05, 0xC7, 0xE6),
            increasedLight: srgb(0x00, 0x5E, 0x7D),
            increasedDark: srgb(0x40, 0xD9, 0xF2)
        )
    )

    /// ピーク値・期限警告・注意喚起専用のオレンジ（`#FF9500`）です。
    nonisolated static let warningPeakOrange = srgb(0xFF, 0x95, 0x00)

    /// アダプター接続中ステータス専用のグリーン（`#34C759`）です。
    nonisolated static let connectedGreen = srgb(0x34, 0xC7, 0x59)

    /// 破壊的操作およびエラー表示専用のレッド（`#FF3B30`）です。
    nonisolated static let destructiveRed = srgb(0xFF, 0x3B, 0x30)

    /// 画面のベースとなる第1階層のシステム背景色です。
    nonisolated static let backgroundPrimary = systemBackgroundPrimary

    /// 補助領域・入力枠などに用いる第2階層のシステム背景色です。
    nonisolated static let backgroundSecondary = systemBackgroundSecondary

    /// グループ化リスト・フォームの背景として用いるシステム背景色です。
    nonisolated static let backgroundGrouped = systemBackgroundGrouped

    /// グループ化背景上のカードや浮き上がった情報面の背景色です。
    nonisolated static let backgroundElevated = systemBackgroundElevated

    /// コンテンツの境界を示す標準のシステム区切り線色です。
    nonisolated static let separator = systemSeparator

    /// カード内や補助境界に用いる控えめなシステム区切り線色です。
    nonisolated static let separatorSubtle = systemSeparator.opacity(0.5)

    /// 主要テキスト向けの第1階層ラベルカラーです。
    nonisolated static let textPrimary = systemTextPrimary

    /// 補助説明向けの第2階層ラベルカラーです。
    nonisolated static let textSecondary = systemTextSecondary

    /// 補足注記やプレースホルダー向けの第3階層ラベルカラーです。
    nonisolated static let textTertiary = systemTextTertiary

    /// 8bit RGB 値から sRGB 色空間の `Color` を構築します。
    ///
    /// 責務: 16進数表記の RGB 成分を SwiftUI の sRGB `Color` へ変換します。
    /// - Parameters:
    ///   - red: 赤成分（0〜255）。
    ///   - green: 緑成分（0〜255）。
    ///   - blue: 青成分（0〜255）。
    /// - Returns: 不透明度 1.0 の sRGB `Color`。
    nonisolated private static func srgb(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Color {
        Color(
            .sRGB,
            red: Double(red) / 255.0,
            green: Double(green) / 255.0,
            blue: Double(blue) / 255.0,
            opacity: 1.0
        )
    }

    #if canImport(UIKit)
    /// UIKit 環境における第1階層システム背景色です。
    nonisolated private static let systemBackgroundPrimary = Color(uiColor: .systemBackground)
    /// UIKit 環境における第2階層システム背景色です。
    nonisolated private static let systemBackgroundSecondary = Color(uiColor: .secondarySystemBackground)
    /// UIKit 環境におけるグループ化システム背景色です。
    nonisolated private static let systemBackgroundGrouped = Color(uiColor: .systemGroupedBackground)
    /// UIKit 環境における浮き上がったグループ背景色です。
    nonisolated private static let systemBackgroundElevated = Color(uiColor: .secondarySystemGroupedBackground)
    /// UIKit 環境における区切り線色です。
    nonisolated private static let systemSeparator = Color(uiColor: .separator)
    /// UIKit 環境における第1階層ラベル色です。
    nonisolated private static let systemTextPrimary = Color(uiColor: .label)
    /// UIKit 環境における第2階層ラベル色です。
    nonisolated private static let systemTextSecondary = Color(uiColor: .secondaryLabel)
    /// UIKit 環境における第3階層ラベル色です。
    nonisolated private static let systemTextTertiary = Color(uiColor: .tertiaryLabel)
    #elseif canImport(AppKit)
    /// AppKit 環境における第1階層システム背景色です。
    nonisolated private static let systemBackgroundPrimary = Color(nsColor: .windowBackgroundColor)
    /// AppKit 環境における第2階層システム背景色です。
    nonisolated private static let systemBackgroundSecondary = Color(nsColor: .controlBackgroundColor)
    /// AppKit 環境におけるグループ化システム背景色です。
    ///
    /// `NSColor.underPageBackgroundColor` はライトでも濃いグレー（`#969696`）に解決され、
    /// 白いカードや文字との階層・コントラストが崩れるため、DESIGN.md の Grouped Background に合わせた固定値を使います。
    /// Light は `#F2F2F7`、Dark は `#282828` として解決されます。
    nonisolated private static let systemBackgroundGrouped = Color(
        AdaptiveColor(
            light: srgb(0xF2, 0xF2, 0xF7),
            dark: srgb(0x28, 0x28, 0x28),
            increasedLight: srgb(0xE5, 0xE5, 0xEA),
            increasedDark: srgb(0x1C, 0x1C, 0x1E)
        )
    )
    /// AppKit 環境における浮き上がった領域の背景色です。
    nonisolated private static let systemBackgroundElevated = Color(nsColor: .textBackgroundColor)
    /// AppKit 環境における区切り線色です。
    nonisolated private static let systemSeparator = Color(nsColor: .separatorColor)
    /// AppKit 環境における第1階層ラベル色です。
    nonisolated private static let systemTextPrimary = Color(nsColor: .labelColor)
    /// AppKit 環境における第2階層ラベル色です。
    nonisolated private static let systemTextSecondary = Color(nsColor: .secondaryLabelColor)
    /// AppKit 環境における第3階層ラベル色です。
    nonisolated private static let systemTextTertiary = Color(nsColor: .tertiaryLabelColor)
    #else
    /// フォールバック環境における第1階層システム背景色です。
    nonisolated private static let systemBackgroundPrimary = Color.clear
    /// フォールバック環境における第2階層システム背景色です。
    nonisolated private static let systemBackgroundSecondary = Color.clear
    /// フォールバック環境におけるグループ化システム背景色です。
    nonisolated private static let systemBackgroundGrouped = Color.clear
    /// フォールバック環境における浮き上がった領域の背景色です。
    nonisolated private static let systemBackgroundElevated = Color.clear
    /// フォールバック環境における区切り線色です。
    nonisolated private static let systemSeparator = Color.secondary.opacity(0.3)
    /// フォールバック環境における第1階層ラベル色です。
    nonisolated private static let systemTextPrimary = Color.primary
    /// フォールバック環境における第2階層ラベル色です。
    nonisolated private static let systemTextSecondary = Color.secondary
    /// フォールバック環境における第3階層ラベル色です。
    nonisolated private static let systemTextTertiary = Color.secondary.opacity(0.6)
    #endif
}

/// 外観モードとコントラスト設定に応じて動的に色を解決する内部プロバイダです。
nonisolated private struct AdaptiveColor: ShapeStyle, Hashable, Sendable {
    /// 標準コントラスト・ライトモード時の色です。
    let light: Color
    /// 標準コントラスト・ダークモード時の色です。
    let dark: Color
    /// 高コントラスト・ライトモード時の色です。
    let increasedLight: Color
    /// 高コントラスト・ダークモード時の色です。
    let increasedDark: Color

    /// 環境値に応じて表示すべき RGB 値を解決します。
    ///
    /// 責務: `colorScheme` と `colorSchemeContrast` から対応する色を選択し `Color.Resolved` を返します。
    /// - Parameter environment: 解決対象の SwiftUI 環境値。
    /// - Returns: 解決済みのカラー値。
    nonisolated func resolve(in environment: EnvironmentValues) -> Color.Resolved {
        let isDark = environment.colorScheme == .dark
        let isIncreased = environment.colorSchemeContrast == .increased
        let selected: Color
        if isDark {
            selected = isIncreased ? increasedDark : dark
        } else {
            selected = isIncreased ? increasedLight : light
        }
        return selected.resolve(in: environment)
    }
}
