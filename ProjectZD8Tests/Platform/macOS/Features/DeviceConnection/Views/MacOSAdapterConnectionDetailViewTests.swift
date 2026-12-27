#if os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `MacOSAdapterConnectionDetailView` の不明表示および接続方式名のロケール解決を検証します。
final class MacOSAdapterConnectionDetailViewTests: XCTestCase {
    /// 不明表示文言が `ja` / `en` / `es` の各ロケールへ追従して変化することを検証します。
    ///
    /// 責務: `unknownText(locale:)` が各言語の翻訳文字列を返し、キー名そのものが露出しないことを確認します。
    func testUnknownTextChangesAcrossLocales() {
        let jaText = MacOSAdapterConnectionDetailView.unknownText(locale: Locale(identifier: "ja"))
        let enText = MacOSAdapterConnectionDetailView.unknownText(locale: Locale(identifier: "en"))
        let esText = MacOSAdapterConnectionDetailView.unknownText(locale: Locale(identifier: "es"))

        XCTAssertEqual(jaText, "システムから取得できません")
        XCTAssertEqual(enText, "Not provided by the system")
        XCTAssertEqual(esText, "No proporcionado por el sistema")

        XCTAssertNotEqual(jaText, enText)
        XCTAssertNotEqual(enText, esText)
        XCTAssertNotEqual(jaText, esText)

        for text in [jaText, enText, esText] {
            XCTAssertNotEqual(text, "settings.adapter.details.unknown")
        }
    }

    /// `.usb` および `.bluetooth` の接続方式名が各ロケールで正しく解決されることを検証します。
    ///
    /// 責務: `transportTitle(for:locale:)` がキー名を露出せず、各方式を明確に区別して返すことを確認します。
    func testTransportTitleResolvesUSBAndBluetoothAcrossLocales() {
        for identifier in ["ja", "en", "es"] {
            let locale = Locale(identifier: identifier)
            let usbTitle = MacOSAdapterConnectionDetailView.transportTitle(for: .usb, locale: locale)
            let bluetoothTitle = MacOSAdapterConnectionDetailView.transportTitle(for: .bluetooth, locale: locale)

            XCTAssertEqual(usbTitle, "USB", "identifier=\(identifier)")
            XCTAssertEqual(bluetoothTitle, "Bluetooth", "identifier=\(identifier)")
            XCTAssertNotEqual(usbTitle, "settings.adapter.transport.usb")
            XCTAssertNotEqual(bluetoothTitle, "settings.adapter.transport.bluetooth")
            XCTAssertNotEqual(usbTitle, bluetoothTitle)
        }
    }

    /// `AdapterTransportMode` の全ケースで有効なローカライズ済み名称が返ることを検証します。
    ///
    /// 責務: 全接続方式で空文字や未解決キーが返らないことを回帰防止として確認します。
    func testTransportTitleCoversAllAdapterTransportModes() {
        let locales = [
            Locale(identifier: "ja"),
            Locale(identifier: "en"),
            Locale(identifier: "es")
        ]

        for mode in AdapterTransportMode.allCases {
            for locale in locales {
                let title = MacOSAdapterConnectionDetailView.transportTitle(for: mode, locale: locale)
                XCTAssertFalse(title.isEmpty)
                XCTAssertFalse(title.hasPrefix("settings."), title)
            }
        }
    }
}
#endif
