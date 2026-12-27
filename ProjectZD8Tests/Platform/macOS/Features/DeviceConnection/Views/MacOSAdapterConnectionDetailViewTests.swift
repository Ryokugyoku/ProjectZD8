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
    /// 責務: 全接続方式で未解決キー（ドット区切りキー）や空文字が返らず、期待名称へ解決されることを回帰防止として確認します。
    func testTransportTitleCoversAllAdapterTransportModes() {
        let locales = [
            Locale(identifier: "ja"),
            Locale(identifier: "en"),
            Locale(identifier: "es")
        ]

        for mode in AdapterTransportMode.allCases {
            let expectedTitle: String = switch mode {
            case .usb: "USB"
            case .bluetooth: "Bluetooth"
            }
            for locale in locales {
                let title = MacOSAdapterConnectionDetailView.transportTitle(for: mode, locale: locale)
                XCTAssertFalse(title.isEmpty)
                XCTAssertFalse(title.contains("."), title)
                XCTAssertEqual(title, expectedTitle, "mode=\(mode), identifier=\(locale.identifier)")
            }
        }
    }

    /// 地域付きロケールおよび未定義ロケール指定時でもキー文字列が露出せず有効な文言へ解決されることを検証します。
    ///
    /// 責務: `ja_JP` / `en_US` / `es_ES` および未翻訳ロケール `fr` でのフォールバック先の妥当性を確認します。
    func testRegionalAndFallbackLocalesResolveWithoutExposingKeys() {
        let regionalCases: [(String, String)] = [
            ("ja_JP", "システムから取得できません"),
            ("en_US", "Not provided by the system"),
            ("es_ES", "No proporcionado por el sistema")
        ]
        for (identifier, expectedUnknown) in regionalCases {
            let locale = Locale(identifier: identifier)
            XCTAssertEqual(MacOSAdapterConnectionDetailView.unknownText(locale: locale), expectedUnknown)
            XCTAssertEqual(MacOSAdapterConnectionDetailView.transportTitle(for: .usb, locale: locale), "USB")
            XCTAssertEqual(
                MacOSAdapterConnectionDetailView.transportTitle(for: .bluetooth, locale: locale),
                "Bluetooth"
            )
        }

        let fallbackLocale = Locale(identifier: "fr")
        let validUnknownTranslations: Set<String> = [
            "システムから取得できません",
            "Not provided by the system",
            "No proporcionado por el sistema"
        ]
        let fallbackUnknown = MacOSAdapterConnectionDetailView.unknownText(locale: fallbackLocale)
        XCTAssertTrue(
            validUnknownTranslations.contains(fallbackUnknown),
            "未翻訳ロケールが有効な既定翻訳へフォールバックしていません: \(fallbackUnknown)"
        )
        XCTAssertFalse(fallbackUnknown.contains("."))

        XCTAssertEqual(MacOSAdapterConnectionDetailView.transportTitle(for: .usb, locale: fallbackLocale), "USB")
        XCTAssertEqual(
            MacOSAdapterConnectionDetailView.transportTitle(for: .bluetooth, locale: fallbackLocale),
            "Bluetooth"
        )
    }

    /// USB 候補の全項目が揃っている場合、`detailRows(for:locale:)` が 7 行を順序どおり等幅フラグ付きで返すことを検証します。
    ///
    /// 責務: 必須 4 行と任意 3 行（`serial`, `vendor_id`, `product_id`）の生成・順序・`monospaced` 指定を確認します。
    func testDetailRowsWithAllFieldsPopulatedForUSB() {
        let adapter = DiscoveredAdapter(
            id: "usb-1",
            transportMode: .usb,
            displayName: "FTDI OBD-II",
            manufacturerName: "FTDI",
            productName: "USB Serial Converter",
            systemIdentifier: "/dev/cu.usbserial-1234",
            serialNumber: "SN-001",
            vendorIdentifier: "0x0403",
            productIdentifier: "0x6001",
            isConnected: true
        )

        let rows = MacOSAdapterConnectionDetailView.detailRows(for: adapter, locale: Locale(identifier: "ja"))

        XCTAssertEqual(rows, [
            .init(id: "transport", titleKey: "settings.adapter.details.transport", value: "USB", monospaced: false),
            .init(id: "manufacturer", titleKey: "settings.adapter.details.manufacturer", value: "FTDI", monospaced: false),
            .init(id: "product", titleKey: "settings.adapter.details.product", value: "USB Serial Converter", monospaced: false),
            .init(id: "identifier", titleKey: "settings.adapter.details.identifier", value: "/dev/cu.usbserial-1234", monospaced: true),
            .init(id: "serial", titleKey: "settings.adapter.details.serial", value: "SN-001", monospaced: true),
            .init(id: "vendor_id", titleKey: "settings.adapter.details.vendor_id", value: "0x0403", monospaced: true),
            .init(id: "product_id", titleKey: "settings.adapter.details.product_id", value: "0x6001", monospaced: true)
        ])
    }

    /// メーカー名・製品名および任意 3 項目が `nil` の場合、ロケール別の不明文言へフォールバックし必須 4 行のみ返すことを検証します。
    ///
    /// 責務: `?? unknown` フォールバックのロケール追従と、`nil` 任意項目が追加されない境界を確認します。
    func testDetailRowsFallbackAndOptionalFieldsOmittedForBluetooth() {
        let adapter = DiscoveredAdapter(
            id: "bt-1",
            transportMode: .bluetooth,
            displayName: "OBDLink CX",
            manufacturerName: nil,
            productName: nil,
            systemIdentifier: "AA:BB:CC:DD:EE:FF",
            serialNumber: nil,
            vendorIdentifier: nil,
            productIdentifier: nil,
            isConnected: false
        )

        let jaRows = MacOSAdapterConnectionDetailView.detailRows(for: adapter, locale: Locale(identifier: "ja"))
        XCTAssertEqual(jaRows, [
            .init(id: "transport", titleKey: "settings.adapter.details.transport", value: "Bluetooth", monospaced: false),
            .init(id: "manufacturer", titleKey: "settings.adapter.details.manufacturer", value: "システムから取得できません", monospaced: false),
            .init(id: "product", titleKey: "settings.adapter.details.product", value: "システムから取得できません", monospaced: false),
            .init(id: "identifier", titleKey: "settings.adapter.details.identifier", value: "AA:BB:CC:DD:EE:FF", monospaced: true)
        ])

        let enRows = MacOSAdapterConnectionDetailView.detailRows(for: adapter, locale: Locale(identifier: "en"))
        XCTAssertEqual(enRows, [
            .init(id: "transport", titleKey: "settings.adapter.details.transport", value: "Bluetooth", monospaced: false),
            .init(id: "manufacturer", titleKey: "settings.adapter.details.manufacturer", value: "Not provided by the system", monospaced: false),
            .init(id: "product", titleKey: "settings.adapter.details.product", value: "Not provided by the system", monospaced: false),
            .init(id: "identifier", titleKey: "settings.adapter.details.identifier", value: "AA:BB:CC:DD:EE:FF", monospaced: true)
        ])
    }

    /// 3 つの任意項目（`serialNumber`・`vendorIdentifier`・`productIdentifier`）が個別に独立して出力制御されることを検証します。
    ///
    /// 責務: 3 つの `if let` 分岐それぞれの有無が他の任意項目へ干渉せず、対応行のみ追加することを確認します。
    func testDetailRowsIncludesIndividualOptionalFieldsOnlyWhenPresent() {
        let locale = Locale(identifier: "en")
        let onlySerial = DiscoveredAdapter(
            id: "opt-1",
            transportMode: .usb,
            displayName: "Adapter 1",
            systemIdentifier: "id-1",
            serialNumber: "SER-1",
            isConnected: true
        )
        XCTAssertEqual(
            MacOSAdapterConnectionDetailView.detailRows(for: onlySerial, locale: locale).map(\.id),
            ["transport", "manufacturer", "product", "identifier", "serial"]
        )

        let onlyVendor = DiscoveredAdapter(
            id: "opt-2",
            transportMode: .usb,
            displayName: "Adapter 2",
            systemIdentifier: "id-2",
            vendorIdentifier: "0x1234",
            isConnected: true
        )
        XCTAssertEqual(
            MacOSAdapterConnectionDetailView.detailRows(for: onlyVendor, locale: locale).map(\.id),
            ["transport", "manufacturer", "product", "identifier", "vendor_id"]
        )

        let onlyProduct = DiscoveredAdapter(
            id: "opt-3",
            transportMode: .usb,
            displayName: "Adapter 3",
            systemIdentifier: "id-3",
            productIdentifier: "0x5678",
            isConnected: true
        )
        XCTAssertEqual(
            MacOSAdapterConnectionDetailView.detailRows(for: onlyProduct, locale: locale).map(\.id),
            ["transport", "manufacturer", "product", "identifier", "product_id"]
        )
    }
}
#endif
