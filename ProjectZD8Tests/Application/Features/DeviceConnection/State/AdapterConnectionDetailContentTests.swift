import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AdapterConnectionDetailContent` の方式・識別子・メタデータ・接続状態・スロット表示構築を検証します。
final class AdapterConnectionDetailContentTests: XCTestCase {
    /// 3 種類の物理接続方式に応じた識別子ラベルキーが返されることを検証します。
    ///
    /// 責務: `.bluetoothLowEnergy` / `.bluetoothClassic` / `.serial` のラベルキー分岐を確認します。
    func testIdentifierTitleKeyForAllTransports() {
        XCTAssertEqual(
            AdapterConnectionDetailContent.identifierTitleKey(for: .bluetoothLowEnergy),
            "ios.settings.adapter.details.peripheral_uuid"
        )
        XCTAssertEqual(
            AdapterConnectionDetailContent.identifierTitleKey(for: .bluetoothClassic),
            "ios.settings.adapter.details.accessory_identifier"
        )
        XCTAssertEqual(
            AdapterConnectionDetailContent.identifierTitleKey(for: .serial),
            "settings.adapter.details.identifier"
        )
    }

    /// `DiscoveredAdapterConnectionState` 全 5 ケースのローカライズキー変換を検証します。
    ///
    /// 責務: 全接続状態ケースが一意かつ正しいキーへ変換されることを確認します。
    func testConnectionStateKeyCoversAllCases() {
        let cases: [(DiscoveredAdapterConnectionState, String)] = [
            (.disconnected, "ios.settings.adapter.connection_state.disconnected"),
            (.connecting, "ios.settings.adapter.connection_state.connecting"),
            (.connected, "ios.settings.adapter.connection_state.connected"),
            (.disconnecting, "ios.settings.adapter.connection_state.disconnecting"),
            (.unknown, "settings.adapter.details.unknown")
        ]
        for (state, expectedKey) in cases {
            XCTAssertEqual(AdapterConnectionDetailContent.connectionStateKey(for: state), expectedKey, "\(state)")
        }
    }

    /// スロット役割に応じた注意文言キーとアクセシビリティヒントキーが返されることを検証します。
    ///
    /// 責務: `.primary` と `.secondary` の文言分岐を確認します。
    func testSlotNoticeAndConfirmHintKeys() {
        XCTAssertEqual(AdapterConnectionDetailContent.detailNoticeKey(for: .primary), "settings.adapter.details.notice")
        XCTAssertEqual(AdapterConnectionDetailContent.detailNoticeKey(for: .secondary), "ios.settings.adapter.details.secondary_notice")
        XCTAssertEqual(AdapterConnectionDetailContent.confirmHintKey(for: .primary), "ios.settings.adapter.details.confirm_hint")
        XCTAssertEqual(AdapterConnectionDetailContent.confirmHintKey(for: .secondary), "ios.settings.adapter.details.secondary_confirm_hint")
    }

    /// Bluetooth Classic 候補の詳細行構成とメーカー名・製品名の取得有無境界を検証します。
    ///
    /// 責務: Classic 方式表示、識別子ラベル、空白トリム、および `nil`/空/空白のみ時の不明キーフォールバックを確認します。
    func testClassicDetailRowsAndMetadataBoundaries() {
        let populated = DiscoveredAdapter(
            id: "classic-1",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            manufacturerName: "  ScanTool.net  ",
            productName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42",
            isConnected: true,
            connectionState: .connected
        )
        let content = AdapterConnectionDetailContent(adapter: populated, slot: .primary)
        XCTAssertEqual(content.titleKey, "settings.adapter.details.title")
        XCTAssertEqual(content.noticeKey, "settings.adapter.details.notice")
        XCTAssertEqual(content.confirmHintKey, "ios.settings.adapter.details.confirm_hint")
        XCTAssertEqual(content.rows, [
            .init(id: "transport", titleKey: "settings.adapter.details.transport", value: .localizedKey("device_connection.transport.bluetooth_classic")),
            .init(id: "display_name", titleKey: "ios.settings.adapter.details.display_name", value: .literal("OBDLink MX+")),
            .init(
                id: "identifier",
                titleKey: "ios.settings.adapter.details.accessory_identifier",
                value: .literal("external-accessory:42"),
                isMonospaced: true
            ),
            .init(
                id: "connection_state",
                titleKey: "ios.settings.adapter.details.connection_state",
                value: .localizedKey("ios.settings.adapter.connection_state.connected")
            ),
            .init(id: "manufacturer", titleKey: "settings.adapter.details.manufacturer", value: .literal("ScanTool.net")),
            .init(id: "product", titleKey: "settings.adapter.details.product", value: .literal("OBDLink MX+"))
        ])

        let missing = DiscoveredAdapter(
            id: "classic-2",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "Classic Unknown",
            manufacturerName: nil,
            productName: "   \n ",
            systemIdentifier: "external-accessory:99",
            isConnected: false,
            connectionState: .disconnected
        )
        let missingContent = AdapterConnectionDetailContent(adapter: missing, slot: .secondary)
        XCTAssertEqual(missingContent.noticeKey, "ios.settings.adapter.details.secondary_notice")
        XCTAssertEqual(missingContent.rows.first { $0.id == "manufacturer" }?.value, .localizedKey("settings.adapter.details.unknown"))
        XCTAssertEqual(missingContent.rows.first { $0.id == "product" }?.value, .localizedKey("settings.adapter.details.unknown"))
    }

    /// BLE 候補の詳細行構成と広告名・Manufacturer Data・Service UUID 一覧の境界を検証します。
    ///
    /// 責務: `advertisementLocalName` / `hasManufacturerData`（3値）/ `bluetoothServiceIdentifiers`（空・複数）を確認します。
    func testBLEDetailRowsAndAdvertisementBoundaries() {
        let populated = DiscoveredAdapter(
            id: "ble-1",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink CX",
            advertisementLocalName: "OBDLINK CX",
            hasManufacturerData: true,
            bluetoothServiceIdentifiers: ["FFF0", "180A"],
            systemIdentifier: "6F1D2C3B-4A59-4E68-8D7C-0123456789AB",
            isConnected: false,
            connectionState: .connecting
        )
        let content = AdapterConnectionDetailContent(adapter: populated, slot: .primary)
        XCTAssertEqual(content.rows, [
            .init(id: "transport", titleKey: "settings.adapter.details.transport", value: .localizedKey("device_connection.transport.ble")),
            .init(id: "display_name", titleKey: "ios.settings.adapter.details.display_name", value: .literal("OBDLink CX")),
            .init(
                id: "identifier",
                titleKey: "ios.settings.adapter.details.peripheral_uuid",
                value: .literal("6F1D2C3B-4A59-4E68-8D7C-0123456789AB"),
                isMonospaced: true
            ),
            .init(
                id: "connection_state",
                titleKey: "ios.settings.adapter.details.connection_state",
                value: .localizedKey("ios.settings.adapter.connection_state.connecting")
            ),
            .init(id: "advertisement_local_name", titleKey: "ios.settings.adapter.details.advertisement_local_name", value: .literal("OBDLINK CX")),
            .init(
                id: "manufacturer_data",
                titleKey: "ios.settings.adapter.details.manufacturer_data",
                value: .localizedKey("ios.settings.adapter.details.available")
            ),
            .init(
                id: "service_uuids",
                titleKey: "ios.settings.adapter.details.service_uuids",
                value: .literal("FFF0\n180A"),
                isMonospaced: true
            )
        ])

        let withoutMfg = DiscoveredAdapter(
            id: "ble-2",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "BLE 2",
            advertisementLocalName: "",
            hasManufacturerData: false,
            bluetoothServiceIdentifiers: [],
            systemIdentifier: "6F1D2C3B-4A59-4E68-8D7C-0123456789AC",
            isConnected: false,
            connectionState: .disconnecting
        )
        let withoutMfgContent = AdapterConnectionDetailContent(adapter: withoutMfg, slot: .primary)
        XCTAssertEqual(withoutMfgContent.rows.first { $0.id == "advertisement_local_name" }?.value, .localizedKey("settings.adapter.details.unknown"))
        XCTAssertEqual(
            withoutMfgContent.rows.first { $0.id == "manufacturer_data" }?.value,
            .localizedKey("ios.settings.adapter.details.not_available")
        )
        XCTAssertEqual(withoutMfgContent.rows.first { $0.id == "service_uuids" }?.value, .localizedKey("settings.adapter.details.unknown"))

        let nilMfg = DiscoveredAdapter(
            id: "ble-3",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "BLE 3",
            hasManufacturerData: nil,
            systemIdentifier: "6F1D2C3B-4A59-4E68-8D7C-0123456789AD",
            isConnected: false,
            connectionState: .unknown
        )
        let nilMfgContent = AdapterConnectionDetailContent(adapter: nilMfg, slot: .primary)
        XCTAssertEqual(nilMfgContent.rows.first { $0.id == "manufacturer_data" }?.value, .localizedKey("settings.adapter.details.unknown"))
    }

    /// USB シリアル候補では共通 4 行のみとなり、BLE・Classic 固有行を含まないことを検証します。
    ///
    /// 責務: `.serial` 時の方式表示・識別子ラベル・固有行空配列を確認します。
    func testSerialDetailRowsContainOnlyCommonRows() {
        let serial = DiscoveredAdapter(
            id: "usb-1",
            transportMode: .usb,
            connectionTransport: .serial,
            displayName: "FTDI OBD",
            systemIdentifier: "/dev/cu.usbserial-10",
            isConnected: true,
            connectionState: .connected
        )
        let content = AdapterConnectionDetailContent(adapter: serial, slot: .primary)
        XCTAssertEqual(content.rows.map(\.id), ["transport", "display_name", "identifier", "connection_state"])
        XCTAssertEqual(content.rows[0].value, .localizedKey("device_connection.transport.usb_serial"))
        XCTAssertEqual(content.rows[2].titleKey, "settings.adapter.details.identifier")
        XCTAssertTrue(content.rows[2].isMonospaced)
    }
}
