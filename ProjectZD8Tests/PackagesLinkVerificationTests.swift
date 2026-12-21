import XCTest
import ZD8Domain

/// ローカル Swift Package `Packages` の `ZD8Domain` モジュールがアプリおよびテストからリンク・参照できることを検証します。
final class PackagesLinkVerificationTests: XCTestCase {
    /// 移行済み `ZD8Domain` の公開シンボルを解決し、型として一致することを検証します。
    ///
    /// 責務: `ZD8Domain` モジュールの公開シンボルへのリンク疎通を確認します。
    func testZD8DomainPublicSymbolsLinkSuccessfully() {
        let request = OBDPIDRequest(service: 0x01, pid: 0x0C)
        XCTAssertEqual(request.service, 0x01)
        XCTAssertEqual(request.pid, 0x0C)
    }
}
