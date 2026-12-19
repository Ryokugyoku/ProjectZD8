import SwiftUI
import XCTest
@testable import ProjectZD8

/// `DesignColorTokens` の動的カラー解決と階層カラートークンを検証します。
@MainActor
final class DesignColorTokensTests: XCTestCase {
    /// プライマリアクセントカラーが Light / Dark で指定の sRGB 値へ解決されることを検証します。
    ///
    /// 責務: `accentCyan` が通常コントラスト環境で `#007DA6`（Light）と `#05C7E6`（Dark）になることを確認します。
    func testAccentCyanResolvesExpectedLightAndDarkRGBValues() {
        let lightEnvironment = makeEnvironment(colorScheme: .light, contrast: .standard)
        let darkEnvironment = makeEnvironment(colorScheme: .dark, contrast: .standard)

        assertSRGB(
            DesignColorTokens.accentCyan,
            in: lightEnvironment,
            red: 0x00,
            green: 0x7D,
            blue: 0xA6
        )
        assertSRGB(
            DesignColorTokens.accentCyan,
            in: darkEnvironment,
            red: 0x05,
            green: 0xC7,
            blue: 0xE6
        )
    }

    /// プライマリアクセントカラーが高コントラスト環境で強調色へ切り替わることを検証します。
    ///
    /// 責務: `accentCyan` が高コントラスト環境で `#005E7D`（Light）と `#40D9F2`（Dark）になることを確認します。
    func testAccentCyanResolvesIncreasedContrastVariants() {
        let increasedLight = makeEnvironment(colorScheme: .light, contrast: .increased)
        let increasedDark = makeEnvironment(colorScheme: .dark, contrast: .increased)

        assertSRGB(
            DesignColorTokens.accentCyan,
            in: increasedLight,
            red: 0x00,
            green: 0x5E,
            blue: 0x7D
        )
        assertSRGB(
            DesignColorTokens.accentCyan,
            in: increasedDark,
            red: 0x40,
            green: 0xD9,
            blue: 0xF2
        )
    }

    /// 状態専用のセマンティックカラーが規定の sRGB 値で定義されていることを検証します。
    ///
    /// 責務: 警告オレンジ・接続グリーン・破壊的レッドの色値が仕様どおりであることを確認します。
    func testSemanticStatusColorsMatchSpecification() {
        let environments = [
            makeEnvironment(colorScheme: .light, contrast: .standard),
            makeEnvironment(colorScheme: .dark, contrast: .standard)
        ]

        for environment in environments {
            assertSRGB(DesignColorTokens.warningPeakOrange, in: environment, red: 0xFF, green: 0x95, blue: 0x00)
            assertSRGB(DesignColorTokens.connectedGreen, in: environment, red: 0x34, green: 0xC7, blue: 0x59)
            assertSRGB(DesignColorTokens.destructiveRed, in: environment, red: 0xFF, green: 0x3B, blue: 0x30)
        }
    }

    /// システム背景・区切り線・テキスト階層の各トークンが有効なカラーへ解決されることを検証します。
    ///
    /// 責務: 全階層トークンが Light / Dark 環境で取得可能であり、`separatorSubtle` の不透明度が控えめであることを確認します。
    func testSystemBackgroundSeparatorAndTextHierarchiesResolve() {
        let tokens: [Color] = [
            DesignColorTokens.backgroundPrimary,
            DesignColorTokens.backgroundSecondary,
            DesignColorTokens.backgroundGrouped,
            DesignColorTokens.backgroundElevated,
            DesignColorTokens.separator,
            DesignColorTokens.separatorSubtle,
            DesignColorTokens.textPrimary,
            DesignColorTokens.textSecondary,
            DesignColorTokens.textTertiary
        ]

        for scheme in [ColorScheme.light, ColorScheme.dark] {
            let environment = makeEnvironment(colorScheme: scheme, contrast: .standard)
            for token in tokens {
                let resolved = token.resolve(in: environment)
                XCTAssertTrue(resolved.red.isFinite)
                XCTAssertTrue(resolved.green.isFinite)
                XCTAssertTrue(resolved.blue.isFinite)
                XCTAssertTrue((0.0 ... 1.0).contains(resolved.opacity))
            }

            let separator = DesignColorTokens.separator.resolve(in: environment)
            let subtle = DesignColorTokens.separatorSubtle.resolve(in: environment)
            XCTAssertEqual(subtle.opacity, separator.opacity * 0.5, accuracy: 0.02)

            let background = DesignColorTokens.backgroundPrimary.resolve(in: environment)
            let primaryText = DesignColorTokens.textPrimary.resolve(in: environment)
            XCTAssertNotEqual(background, primaryText)
        }
    }

    #if os(macOS)
    /// macOS のグループ化背景が外観モードに応じた明るさへ解決されることを検証します。
    ///
    /// 責務: `backgroundGrouped` が Light で `#F2F2F7`、Dark で `#282828` になり、
    /// ライト時に暗いグレー（Issue #46）へ戻らないことを確認します。
    func testMacOSBackgroundGroupedResolvesLightAndDarkValues() {
        let light = makeEnvironment(colorScheme: .light, contrast: .standard)
        let dark = makeEnvironment(colorScheme: .dark, contrast: .standard)

        assertSRGB(DesignColorTokens.backgroundGrouped, in: light, red: 0xF2, green: 0xF2, blue: 0xF7)
        assertSRGB(DesignColorTokens.backgroundGrouped, in: dark, red: 0x28, green: 0x28, blue: 0x28)
    }

    /// macOS のグループ化背景が高コントラスト環境で階層差を強めた色へ切り替わることを検証します。
    ///
    /// 責務: `backgroundGrouped` が高コントラストで `#E5E5EA`（Light）と `#1C1C1E`（Dark）になることを確認します。
    func testMacOSBackgroundGroupedResolvesIncreasedContrastVariants() {
        let increasedLight = makeEnvironment(colorScheme: .light, contrast: .increased)
        let increasedDark = makeEnvironment(colorScheme: .dark, contrast: .increased)

        assertSRGB(DesignColorTokens.backgroundGrouped, in: increasedLight, red: 0xE5, green: 0xE5, blue: 0xEA)
        assertSRGB(DesignColorTokens.backgroundGrouped, in: increasedDark, red: 0x1C, green: 0x1C, blue: 0x1E)
    }
    #endif

    /// 検証用の SwiftUI 環境値を構築します。
    ///
    /// 責務: 指定した外観モードとコントラスト設定を持つ `EnvironmentValues` を返します。
    private func makeEnvironment(
        colorScheme: ColorScheme,
        contrast: ColorSchemeContrast
    ) -> EnvironmentValues {
        var environment = EnvironmentValues()
        environment.colorScheme = colorScheme
        environment._colorSchemeContrast = contrast
        return environment
    }

    /// 対象カラーが指定環境で期待する 8bit sRGB 値へ解決されることを検証します。
    ///
    /// 責務: sRGB 空間の各成分（0〜255）と不透明度 1.0 を許容誤差範囲内で比較します。
    private func assertSRGB(
        _ color: Color,
        in environment: EnvironmentValues,
        red: UInt8,
        green: UInt8,
        blue: UInt8,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let resolved = color.resolve(in: environment)
        XCTAssertEqual(resolved.red, Float(red) / 255.0, accuracy: 0.002, file: file, line: line)
        XCTAssertEqual(resolved.green, Float(green) / 255.0, accuracy: 0.002, file: file, line: line)
        XCTAssertEqual(resolved.blue, Float(blue) / 255.0, accuracy: 0.002, file: file, line: line)
        XCTAssertEqual(resolved.opacity, 1.0, accuracy: 0.002, file: file, line: line)
    }
}
