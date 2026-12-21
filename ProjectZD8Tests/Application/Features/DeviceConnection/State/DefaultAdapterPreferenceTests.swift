import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `DefaultAdapterPreference` のデモ判定と接続終端照合を検証します。
final class DefaultAdapterPreferenceTests: XCTestCase {
    /// 予約済みデモ識別子のみ `isDemoAdapter` が `true` になることを検証します。
    ///
    /// 責務: USB/BLE デモ設定と物理設定の区別を確認します。
    func testIsDemoAdapter() {
        for identifier in DemoOBDAdapterIdentifierPolicy.allSystemIdentifiers {
            let demoPreference = DefaultAdapterPreference(
                adapterID: "demo",
                transportMode: .bluetooth,
                connectionTransport: .bluetoothLowEnergy,
                displayName: "Demo",
                systemIdentifier: identifier
            )
            XCTAssertTrue(demoPreference.isDemoAdapter, identifier)
        }

        let livePreference = DefaultAdapterPreference(
            adapterID: "live",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink MX+",
            systemIdentifier: "6F1D2C3B-0000-4000-8000-00000000000A"
        )
        XCTAssertFalse(livePreference.isDemoAdapter)
    }

    /// `matches(_ endpoint:)` が通信方式とシステム識別子を大文字小文字無視・空白トリムで照合することを検証します。
    ///
    /// 責務: 同一アダプター判定の境界条件（方式違い、識別子違い、空文字）を確認します。
    func testMatchesEndpoint() {
        let preference = DefaultAdapterPreference(
            adapterID: "ble-a",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "Adapter A",
            systemIdentifier: "6F1D2C3B-0000-4000-8000-00000000000A"
        )

        let sameEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: " 6f1d2c3b-0000-4000-8000-00000000000a ",
            displayName: "Renamed Adapter"
        )
        let differentTransport = OBDConnectionEndpoint(
            transport: .bluetoothClassic,
            systemIdentifier: "6F1D2C3B-0000-4000-8000-00000000000A",
            displayName: "Classic"
        )
        let differentIdentifier = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: "6F1D2C3B-0000-4000-8000-00000000000B",
            displayName: "Adapter B"
        )
        let blankEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: "   ",
            displayName: "Blank"
        )

        XCTAssertTrue(preference.matches(sameEndpoint))
        XCTAssertFalse(preference.matches(differentTransport))
        XCTAssertFalse(preference.matches(differentIdentifier))
        XCTAssertFalse(preference.matches(blankEndpoint))
    }
}
