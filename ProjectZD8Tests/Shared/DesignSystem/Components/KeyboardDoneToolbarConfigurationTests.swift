import Foundation
import XCTest
@testable import ProjectZD8

/// `KeyboardDoneToolbarConfiguration` の初期化・空白正規化・完了実行分岐・同値性を検証します。
final class KeyboardDoneToolbarConfigurationTests: XCTestCase {
    /// 引数なしの初期化で既定の文言キーとアクセシビリティ識別子が設定されることを検証します。
    ///
    /// 責務: 既定定数 `"common.done"` と `"ios-keyboard-done-button"` が初期値として保持されることを確認します。
    func testDefaultInitializationUsesDefaultTitleKeyAndIdentifier() {
        let configuration = KeyboardDoneToolbarConfiguration()

        XCTAssertEqual(configuration.titleKey, KeyboardDoneToolbarConfiguration.defaultTitleKey)
        XCTAssertEqual(configuration.titleKey, "common.done")
        XCTAssertEqual(
            configuration.accessibilityIdentifier,
            KeyboardDoneToolbarConfiguration.defaultAccessibilityIdentifier
        )
        XCTAssertEqual(configuration.accessibilityIdentifier, "ios-keyboard-done-button")
    }

    /// 有効なカスタム値が前後空白をトリミングしたうえで保持されることを検証します。
    ///
    /// 責務: 通常値および前後空白付きの値が正しく正規化・保持されることを確認します。
    func testCustomInitializationPreservesAndTrimsNonEmptyValues() {
        let plain = KeyboardDoneToolbarConfiguration(
            titleKey: "action.save",
            accessibilityIdentifier: "save-button"
        )
        XCTAssertEqual(plain.titleKey, "action.save")
        XCTAssertEqual(plain.accessibilityIdentifier, "save-button")

        let padded = KeyboardDoneToolbarConfiguration(
            titleKey: "  custom.done \n",
            accessibilityIdentifier: "\t custom-done-id  "
        )
        XCTAssertEqual(padded.titleKey, "custom.done")
        XCTAssertEqual(padded.accessibilityIdentifier, "custom-done-id")
    }

    /// 空文字や空白・改行のみの入力が既定値へフォールバックすることを検証します。
    ///
    /// 責務: 境界値（空文字・スペース・タブ・改行のみ）で各プロパティが独立して既定値へ正規化されることを確認します。
    func testEmptyAndWhitespaceOnlyInputsFallbackToDefaults() {
        let emptyBoth = KeyboardDoneToolbarConfiguration(titleKey: "", accessibilityIdentifier: "")
        XCTAssertEqual(emptyBoth.titleKey, KeyboardDoneToolbarConfiguration.defaultTitleKey)
        XCTAssertEqual(
            emptyBoth.accessibilityIdentifier,
            KeyboardDoneToolbarConfiguration.defaultAccessibilityIdentifier
        )

        let whitespaceBoth = KeyboardDoneToolbarConfiguration(
            titleKey: "   \n\t ",
            accessibilityIdentifier: "\n  \t"
        )
        XCTAssertEqual(whitespaceBoth.titleKey, KeyboardDoneToolbarConfiguration.defaultTitleKey)
        XCTAssertEqual(
            whitespaceBoth.accessibilityIdentifier,
            KeyboardDoneToolbarConfiguration.defaultAccessibilityIdentifier
        )

        let whitespaceTitleOnly = KeyboardDoneToolbarConfiguration(
            titleKey: " \n ",
            accessibilityIdentifier: "custom-id"
        )
        XCTAssertEqual(whitespaceTitleOnly.titleKey, KeyboardDoneToolbarConfiguration.defaultTitleKey)
        XCTAssertEqual(whitespaceTitleOnly.accessibilityIdentifier, "custom-id")

        let whitespaceIdentifierOnly = KeyboardDoneToolbarConfiguration(
            titleKey: "custom.key",
            accessibilityIdentifier: " \t "
        )
        XCTAssertEqual(whitespaceIdentifierOnly.titleKey, "custom.key")
        XCTAssertEqual(
            whitespaceIdentifierOnly.accessibilityIdentifier,
            KeyboardDoneToolbarConfiguration.defaultAccessibilityIdentifier
        )
    }

    /// `customAction` 指定時は `customAction` のみが実行され、`defaultDismiss` が呼ばれないことを検証します。
    ///
    /// 責務: `performDone` のカスタム処理優先分岐を確認します。
    func testPerformDoneInvokesCustomActionOnlyWhenProvided() {
        let configuration = KeyboardDoneToolbarConfiguration()
        var customCallCount = 0
        var defaultCallCount = 0

        configuration.performDone(
            customAction: { customCallCount += 1 },
            defaultDismiss: { defaultCallCount += 1 }
        )

        XCTAssertEqual(customCallCount, 1)
        XCTAssertEqual(defaultCallCount, 0)
    }

    /// `customAction` 未指定時は `defaultDismiss` のみが実行されることを検証します。
    ///
    /// 責務: `performDone` の既定閉鎖処理フォールバック分岐を確認します。
    func testPerformDoneInvokesDefaultDismissWhenCustomActionIsNil() {
        let configuration = KeyboardDoneToolbarConfiguration()
        var defaultCallCount = 0

        configuration.performDone(
            customAction: nil,
            defaultDismiss: { defaultCallCount += 1 }
        )

        XCTAssertEqual(defaultCallCount, 1)
    }

    /// `Equatable` 比較が正規化後の値に基づいて判定されることを検証します。
    ///
    /// 責務: 既定値フォールバック結果やトリミング後の一致・不一致を正しく判定できることを確認します。
    func testEquatableReflectsNormalizedProperties() {
        let defaultConfig = KeyboardDoneToolbarConfiguration()
        let fallbackConfig = KeyboardDoneToolbarConfiguration(
            titleKey: "  ",
            accessibilityIdentifier: "\n"
        )
        XCTAssertEqual(defaultConfig, fallbackConfig)

        let trimmedConfig = KeyboardDoneToolbarConfiguration(
            titleKey: " custom.done ",
            accessibilityIdentifier: " custom-id "
        )
        let exactConfig = KeyboardDoneToolbarConfiguration(
            titleKey: "custom.done",
            accessibilityIdentifier: "custom-id"
        )
        XCTAssertEqual(trimmedConfig, exactConfig)

        let differentTitle = KeyboardDoneToolbarConfiguration(
            titleKey: "other.done",
            accessibilityIdentifier: "custom-id"
        )
        let differentIdentifier = KeyboardDoneToolbarConfiguration(
            titleKey: "custom.done",
            accessibilityIdentifier: "other-id"
        )
        XCTAssertNotEqual(exactConfig, differentTitle)
        XCTAssertNotEqual(exactConfig, differentIdentifier)
    }
}
