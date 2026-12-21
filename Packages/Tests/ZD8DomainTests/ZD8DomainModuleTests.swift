import XCTest
@testable import ZD8Domain

/// `ZD8DomainModule` の公開仕様を検証します。
final class ZD8DomainModuleTests: XCTestCase {
    /// 責務: モジュール識別子が期待どおり `"ZD8Domain"` であることを確かめます。
    func testIdentifierMatchesModuleName() {
        XCTAssertEqual(ZD8DomainModule.identifier, "ZD8Domain")
    }
}
