#if os(macOS)
import SwiftUI
import XCTest
@testable import ProjectZD8

/// macOSサイドバーの遷移先が、ホームへ統合したリアルタイム表示を含まない6件で、⌘1〜⌘6を重複なく持つことを検証します。
@MainActor
final class MacOSSidebarDestinationTests: XCTestCase {
    /// 遷移先は home・analysis・history・maintenance・garage・settings の6件をこの順で持ちます。
    ///
    /// 責務: `allCases` の件数と順序を確かめます。
    func testAllCasesAreSixDestinationsInOrder() {
        XCTAssertEqual(
            MacOSSidebarDestination.allCases,
            [.home, .analysis, .history, .maintenance, .garage, .settings]
        )
    }

    /// 削除したリアルタイム表示の遷移先は rawValue から生成できません。
    ///
    /// 責務: `liveLog` が遷移先として存在しないことを確かめます。
    func testLiveLogIsNotADestination() {
        XCTAssertNil(MacOSSidebarDestination(rawValue: "liveLog"))
    }

    /// 各遷移先の rawValue と id は UI テスト識別子 `macos-sidebar-<rawValue>` の元となる固定値です。
    ///
    /// 責務: 全遷移先の `rawValue` と `id` を確かめます。
    func testRawValuesAndIDsAreStable() {
        let expected: [MacOSSidebarDestination: String] = [
            .home: "home",
            .analysis: "analysis",
            .history: "history",
            .maintenance: "maintenance",
            .garage: "garage",
            .settings: "settings"
        ]

        XCTAssertEqual(expected.count, MacOSSidebarDestination.allCases.count)
        for (destination, rawValue) in expected {
            XCTAssertEqual(destination.rawValue, rawValue)
            XCTAssertEqual(destination.id, rawValue)
            XCTAssertEqual(MacOSSidebarDestination(rawValue: rawValue), destination)
        }
    }

    /// ショートカットは home ⌘1、analysis ⌘2、history ⌘3、maintenance ⌘4、garage ⌘5、settings ⌘6 です。
    ///
    /// 責務: 全遷移先の `shortcut` の対応を確かめます。
    func testShortcutsAreCommandOneThroughSix() {
        let expected: [MacOSSidebarDestination: Character] = [
            .home: "1",
            .analysis: "2",
            .history: "3",
            .maintenance: "4",
            .garage: "5",
            .settings: "6"
        ]

        XCTAssertEqual(expected.count, MacOSSidebarDestination.allCases.count)
        for (destination, number) in expected {
            XCTAssertEqual(destination.shortcut.character, number, "\(destination)")
        }
    }

    /// ショートカットは遷移先どうしで重複しません。
    ///
    /// 責務: `shortcut` の一意性を確かめます。
    func testShortcutsAreUnique() {
        let destinations = MacOSSidebarDestination.allCases

        XCTAssertEqual(Set(destinations.map(\.shortcut.character)).count, destinations.count)
    }

    /// タイトルは遷移先ごとのローカライズキーです。
    ///
    /// 責務: 全遷移先の `title` を確かめます。
    func testTitleKeys() {
        let expected: [MacOSSidebarDestination: LocalizedStringKey] = [
            .home: "sidebar.home",
            .analysis: "sidebar.analysis",
            .history: "sidebar.connection_history",
            .maintenance: "sidebar.maintenance",
            .garage: "sidebar.garage",
            .settings: "sidebar.settings"
        ]

        XCTAssertEqual(expected.count, MacOSSidebarDestination.allCases.count)
        for (destination, key) in expected {
            XCTAssertEqual(destination.title, key, "\(destination)")
        }
    }

    /// 遷移先のSF Symbol名は遷移先ごとの固定値です。
    ///
    /// 責務: 全遷移先の `systemImage` を確かめます。
    func testSystemImages() {
        let expected: [MacOSSidebarDestination: String] = [
            .home: "house.fill",
            .analysis: "chart.xyaxis.line",
            .history: "clock.arrow.circlepath",
            .maintenance: "wrench.adjustable.fill",
            .garage: "car.2.fill",
            .settings: "slider.horizontal.3"
        ]

        XCTAssertEqual(expected.count, MacOSSidebarDestination.allCases.count)
        for (destination, symbol) in expected {
            XCTAssertEqual(destination.systemImage, symbol, "\(destination)")
        }
    }
}
#endif
