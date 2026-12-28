import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `UserDefaultsOBDPollingPresetStore` の既定値・保存の往復・不正な保存値の扱い・削除を検証します。
///
/// 仕様: 未保存・文字列以外の値・未知の識別子は既定の `.balanced` として読みます。
@MainActor
final class UserDefaultsOBDPollingPresetStoreTests: XCTestCase {
    /// このテストが作った UserDefaults スイート名です。終了時に消します。
    private var suiteNames: [String] = []
    /// 検証に使う保存キーです。
    private let key = "test.obdPollingPreset"

    /// テストで作ったスイートを消します。
    ///
    /// 責務: 他のテストや実環境へ設定を残さないよう、作ったスイートの永続領域を削除します。
    override func tearDown() {
        for name in suiteNames {
            UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        }
        suiteNames = []
        super.tearDown()
    }

    /// 専用の空スイートを作ります。
    ///
    /// 責務: 一意な名前のスイートを作り、終了時の削除対象に登録します。
    /// - Returns: 空の UserDefaults。
    private func makeSuite() throws -> UserDefaults {
        let name = "UserDefaultsOBDPollingPresetStoreTests.\(UUID().uuidString)"
        suiteNames.append(name)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// 未保存時は既定の `.balanced` です。
    ///
    /// 責務: 空のスイートで `load()` が `.balanced` を返すことを確認します。
    func testLoadIsBalancedWhenUnset() throws {
        let store = UserDefaultsOBDPollingPresetStore(defaults: try makeSuite(), key: key)

        XCTAssertEqual(store.load(), .balanced)
    }

    /// 保存した値が即時読め、同じスイートの別インスタンスからも同じ値が読めます。
    ///
    /// 責務: 3つの選択肢それぞれで保存の往復を確認します。
    func testSavedValueRoundTripsForEveryPreset() throws {
        let defaults = try makeSuite()
        let store = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key)

        for preset in OBDPollingPreset.allCases {
            store.save(preset)

            XCTAssertEqual(store.load(), preset)
            XCTAssertEqual(UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key).load(), preset)
        }
    }

    /// 保存し直すと最後の値になります。
    ///
    /// 責務: 上書き保存が読み出しへ反映されることを確認します。
    func testLastSaveWins() throws {
        let store = UserDefaultsOBDPollingPresetStore(defaults: try makeSuite(), key: key)

        store.save(.comprehensive)
        store.save(.fast)

        XCTAssertEqual(store.load(), .fast)
    }

    /// 文字列でない値(`Int`・`Bool`・`Data`)が入っていたら既定の `.balanced` です。
    ///
    /// 責務: 型の違う保存値を既定の `.balanced` へ落とすことを確認します。
    func testNonStringValueFallsBackToBalanced() throws {
        let defaults = try makeSuite()
        let store = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key)

        defaults.set(42, forKey: key)
        XCTAssertEqual(store.load(), .balanced)
        defaults.set(true, forKey: key)
        XCTAssertEqual(store.load(), .balanced)
        defaults.set(Data([1, 2]), forKey: key)
        XCTAssertEqual(store.load(), .balanced)
    }

    /// 未知の文字列が入っていたら既定の `.balanced` です。
    ///
    /// 責務: 定義外・大文字小文字違い・空文字の保存値を既定の `.balanced` へ落とすことを確認します。
    func testUnknownStringValueFallsBackToBalanced() throws {
        let defaults = try makeSuite()
        let store = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key)

        for invalid in ["", "unknown", "FAST", "standard", "balanced "] {
            defaults.set(invalid, forKey: key)

            XCTAssertEqual(store.load(), .balanced, invalid)
        }
    }

    /// 保存先のキーごとに値が分かれます。
    ///
    /// 責務: 別のキーのストアへ値が漏れないことを確認します。
    func testDifferentKeysAreIsolated() throws {
        let defaults = try makeSuite()
        let first = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key)
        let second = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key + ".other")

        first.save(.comprehensive)

        XCTAssertEqual(second.load(), .balanced)
    }

    /// 既定のキーで保存した値を、同じスイートの既定のキーのストアが読めます。
    ///
    /// 責務: キー省略時の保存と読み出しが対応し、既定キー名が使われることを確認します。
    func testDefaultKeyRoundTrips() throws {
        let defaults = try makeSuite()

        UserDefaultsOBDPollingPresetStore(defaults: defaults).save(.comprehensive)

        XCTAssertEqual(UserDefaultsOBDPollingPresetStore(defaults: defaults).load(), .comprehensive)
        XCTAssertEqual(defaults.string(forKey: "deviceConnection.obdPollingPreset"), "comprehensive")
    }

    /// `remove()` により保存値が削除され別キーへ影響せず既定の `.balanced` へ戻ることを検証します。
    ///
    /// 責務: `remove()` 後に該当キーのみ削除され `load()` が `.balanced` へ戻ることを確認します。
    func testRemoveClearsOnlyTargetKey() throws {
        let defaults = try makeSuite()
        let first = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key)
        let second = UserDefaultsOBDPollingPresetStore(defaults: defaults, key: key + ".other")
        first.save(.comprehensive)
        second.save(.fast)

        first.remove()

        XCTAssertEqual(first.load(), .balanced)
        XCTAssertNil(defaults.object(forKey: key))
        XCTAssertEqual(second.load(), .fast)
    }
}
