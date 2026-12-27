#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSPIDExplorerDiscoverySection.sessionLabel(_:locale:)` の日時ロケール追従と車両名連結を検証します。
@MainActor
final class IOSPIDExplorerDiscoverySectionTests: XCTestCase {
    /// 検証対象の基準日時（2025-03-15 12:00:00 UTC）です。
    private let referenceDate = Date(timeIntervalSince1970: 1_742_040_000)

    /// 車両未設定（`nil`）と空文字車両名（`""`）では日時文字列のみを返し、`ja` / `en` / `es` で書式が切り替わることを検証します。
    ///
    /// 責務: ロケール切替で日時書式が実際に変化することと、空車両名が区切り文字 `" · "` を付けないことを確認します。
    func testSessionLabelWithoutVehicleNameFollowsJaEnEsLocales() {
        let jaLocale = Locale(identifier: "ja")
        let enLocale = Locale(identifier: "en")
        let esLocale = Locale(identifier: "es")

        let nilVehicleSession = ConnectionSession(
            accountIdentifier: "account-pid-test",
            startedAt: referenceDate,
            vehicle: nil
        )
        let emptyNameSession = ConnectionSession(
            accountIdentifier: "account-pid-test",
            startedAt: referenceDate,
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "", displayIdentifier: "JF1ZD8A11P9000001")
        )

        let jaLabel = IOSPIDExplorerDiscoverySection.sessionLabel(nilVehicleSession, locale: jaLocale)
        let enLabel = IOSPIDExplorerDiscoverySection.sessionLabel(nilVehicleSession, locale: enLocale)
        let esLabel = IOSPIDExplorerDiscoverySection.sessionLabel(nilVehicleSession, locale: esLocale)

        XCTAssertFalse(jaLabel.isEmpty)
        XCTAssertFalse(enLabel.isEmpty)
        XCTAssertFalse(esLabel.isEmpty)
        XCTAssertFalse(jaLabel.contains(" · "))
        XCTAssertFalse(enLabel.contains(" · "))
        XCTAssertFalse(esLabel.contains(" · "))

        XCTAssertTrue(jaLabel.contains("2025/"), "ja=\(jaLabel)")
        XCTAssertTrue(enLabel.contains("/2025"), "en=\(enLabel)")
        XCTAssertTrue(esLabel.contains("/2025"), "es=\(esLabel)")
        XCTAssertEqual(Set([jaLabel, enLabel, esLabel]).count, 3, "ja=\(jaLabel), en=\(enLabel), es=\(esLabel)")

        XCTAssertEqual(IOSPIDExplorerDiscoverySection.sessionLabel(emptyNameSession, locale: jaLocale), jaLabel)
        XCTAssertEqual(IOSPIDExplorerDiscoverySection.sessionLabel(emptyNameSession, locale: enLocale), enLabel)
        XCTAssertEqual(IOSPIDExplorerDiscoverySection.sessionLabel(emptyNameSession, locale: esLocale), esLabel)
    }

    /// 車両名があるセッションでは、各ロケールの日時文字列の後ろに `" · <車両名>"` が連結されることを検証します。
    ///
    /// 責務: 車両名ありと `nil` の差が正確に `" · <車両名>"` であり、`ja` / `en` / `es` の全ロケールで維持されることを確認します。
    func testSessionLabelWithVehicleNameAppendsSeparatorAcrossJaEnEsLocales() {
        let vehicleSession = ConnectionSession(
            accountIdentifier: "account-pid-test",
            startedAt: referenceDate,
            vehicle: ConnectionSessionVehicle(id: VehicleID(), name: "BRZ ZD8", displayIdentifier: "JF1ZD8A11P9000001")
        )
        let baseSession = ConnectionSession(
            accountIdentifier: "account-pid-test",
            startedAt: referenceDate,
            vehicle: nil
        )

        var labeledByLocale: [String] = []
        for identifier in ["ja", "en", "es"] {
            let targetLocale = Locale(identifier: identifier)
            let baseLabel = IOSPIDExplorerDiscoverySection.sessionLabel(baseSession, locale: targetLocale)
            let fullLabel = IOSPIDExplorerDiscoverySection.sessionLabel(vehicleSession, locale: targetLocale)

            XCTAssertEqual(fullLabel, "\(baseLabel) · BRZ ZD8", "locale=\(identifier)")
            labeledByLocale.append(fullLabel)
        }
        XCTAssertEqual(Set(labeledByLocale).count, 3, "labeledByLocale=\(labeledByLocale)")
    }
}
#endif
