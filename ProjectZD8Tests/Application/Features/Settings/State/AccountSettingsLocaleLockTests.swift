import Foundation
import XCTest
@testable import ProjectZD8

/// `AccountSettingsLocaleLock` の初期化・更新・並行読み書き安全性を検証します。
final class AccountSettingsLocaleLockTests: XCTestCase {
    /// 初期生成時に指定したロケールが即座に読み取れることを検証します。
    ///
    /// 責務: ロック保持型の初期状態と `current()` の返却値が一致することを確認します。
    func testInitialLocaleIsReadableViaCurrent() {
        let localeLock = AccountSettingsLocaleLock(initialLocale: Locale(identifier: "ja"))

        XCTAssertEqual(localeLock.current().identifier, "ja")
    }

    /// `update(_:)` で差し替えたロケールが後続の `current()` へ反映されることを検証します。
    ///
    /// 責務: 複数回の更新に対して常に最新のロケールだけを保持することを確認します。
    func testUpdateReplacesStoredLocale() {
        let localeLock = AccountSettingsLocaleLock(initialLocale: Locale(identifier: "ja"))

        localeLock.update(Locale(identifier: "en"))
        XCTAssertEqual(localeLock.current().identifier, "en")

        localeLock.update(Locale(identifier: "es"))
        XCTAssertEqual(localeLock.current().identifier, "es")
    }

    /// 複数タスクから同時に更新と読み取りを行っても有効なロケールだけが返ることを検証します。
    ///
    /// 責務: 非 `@MainActor` コンテキストを含む並行アクセス下でデータ競合や破壊が起きないことを確認します。
    func testConcurrentReadsAndUpdatesRemainConsistent() async {
        let allowedIdentifiers = ["ja", "en", "es"]
        let localeLock = AccountSettingsLocaleLock(initialLocale: Locale(identifier: "ja"))

        await withTaskGroup(of: Void.self) { group in
            for iteration in 0..<50 {
                let identifier = allowedIdentifiers[iteration % allowedIdentifiers.count]
                group.addTask {
                    localeLock.update(Locale(identifier: identifier))
                }
                group.addTask {
                    let readIdentifier = localeLock.current().identifier
                    XCTAssertTrue(allowedIdentifiers.contains(readIdentifier))
                }
            }
        }

        localeLock.update(Locale(identifier: "es"))
        let detachedRead = await Task.detached {
            localeLock.current().identifier
        }.value
        XCTAssertEqual(detachedRead, "es")
    }
}
