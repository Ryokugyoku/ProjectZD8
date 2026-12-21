import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `UserDefaultsLegacyVehicleCatalogStore` の旧キャッシュ読出・破損耐性・削除を検証します。
@MainActor
final class UserDefaultsLegacyVehicleCatalogStoreTests: XCTestCase {
    private var suiteName: String!
    private var defaults: UserDefaults!

    override func setUp() async throws {
        try await super.setUp()
        suiteName = "UserDefaultsLegacyVehicleCatalogStoreTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        defaults = nil
        suiteName = nil
        try await super.tearDown()
    }

    /// 保存された旧カタログを読み出し、移行後のクリアで対象アカウントキーのみ消去することを検証します。
    ///
    /// 責務: 旧キー読込、別アカウントキー非干渉、削除後の空返却を確認します。
    func testReadsAndClearsAccountScopedLegacyCache() throws {
        let store = UserDefaultsLegacyVehicleCatalogStore(defaults: defaults)
        let vehicleA = VehicleProfile(vin: "VIN-A", name: "BRZ A", updatedAt: Date(timeIntervalSince1970: 100))
        let vehicleB = VehicleProfile(vin: "VIN-B", name: "BRZ B", updatedAt: Date(timeIntervalSince1970: 200))

        defaults.set(try JSONEncoder().encode([vehicleA]), forKey: UserDefaultsLegacyVehicleCatalogStore.cacheKey(for: "account-a"))
        defaults.set(try JSONEncoder().encode([vehicleB]), forKey: UserDefaultsLegacyVehicleCatalogStore.cacheKey(for: "account-b"))

        XCTAssertEqual(store.legacyVehicles(for: "account-a"), [vehicleA])
        XCTAssertEqual(store.legacyVehicles(for: "account-b"), [vehicleB])

        store.clearLegacyCache(for: "account-a")

        XCTAssertTrue(store.legacyVehicles(for: "account-a").isEmpty)
        XCTAssertEqual(store.legacyVehicles(for: "account-b"), [vehicleB])
    }

    /// 未保存および破損データ時はクラッシュせず空配列を返すことを検証します。
    ///
    /// 責務: 未移行ユーザーや破損 JSON の安全フォールバックを確認します。
    func testReturnsEmptyArrayWhenMissingOrCorrupted() {
        let store = UserDefaultsLegacyVehicleCatalogStore(defaults: defaults)
        XCTAssertTrue(store.legacyVehicles(for: "missing-account").isEmpty)

        defaults.set(Data("not-json".utf8), forKey: UserDefaultsLegacyVehicleCatalogStore.cacheKey(for: "corrupted"))
        XCTAssertTrue(store.legacyVehicles(for: "corrupted").isEmpty)
    }

    /// `cacheKey` が `vehicle.catalog.v1.<sha256>` 形式かつアカウントごとに一意であることを検証します。
    ///
    /// 責務: 旧 `CloudKitVehicleRepository` と互換のキー形式を確認します。
    func testCacheKeyFormatUsesAccountFingerprint() {
        let key = UserDefaultsLegacyVehicleCatalogStore.cacheKey(for: "account-a")
        XCTAssertTrue(key.hasPrefix("vehicle.catalog.v1."))
        XCTAssertNotEqual(key, UserDefaultsLegacyVehicleCatalogStore.cacheKey(for: "account-b"))
        XCTAssertEqual(key.count, "vehicle.catalog.v1.".count + 64)
    }
}
