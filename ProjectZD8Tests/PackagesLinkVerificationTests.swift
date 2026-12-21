import XCTest
import ZD8Domain

/// ローカル Swift Package `Packages` の `ZD8Domain` モジュールがアプリおよびテストからリンク・参照できることを検証します。
final class PackagesLinkVerificationTests: XCTestCase {
    /// `ZD8DomainModule.identifier` が期待どおりのモジュール識別子を返します。
    ///
    /// 責務: `ZD8Domain` モジュールの公開シンボルへのリンク疎通を確認します。
    func testZD8DomainModuleIdentifierMatchesExpectedValue() {
        XCTAssertEqual(ZD8DomainModule.identifier, "ZD8Domain")
    }
}
