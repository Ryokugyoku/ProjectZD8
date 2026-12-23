import XCTest
@testable import ProjectZD8

/// `VehicleLookupSessionConfiguration` の `ephemeral` 設定・プライバシー保護・タイムアウトを検証します。
final class VehicleLookupSessionConfigurationTests: XCTestCase {
    /// 既定構成が Cookie 無効・キャッシュ無効・10 秒タイムアウト・固定 UA であることを確認します。
    ///
    /// 責務: 既定引数のまま生成した `URLSessionConfiguration` の全セキュリティ／プライバシー設定を検証します。
    func testDefaultConfigurationDisablesCookiesCacheAndSetsTimeouts() {
        let configuration = VehicleLookupSessionConfiguration.make()

        XCTAssertEqual(configuration.httpCookieAcceptPolicy, .never)
        XCTAssertFalse(configuration.httpShouldSetCookies)
        XCTAssertNil(configuration.httpCookieStorage)
        XCTAssertNil(configuration.urlCache)
        XCTAssertEqual(configuration.requestCachePolicy, .reloadIgnoringLocalCacheData)
        XCTAssertEqual(configuration.httpAdditionalHeaders as? [String: String], ["User-Agent": "RevTorqueInsight"])
        XCTAssertEqual(configuration.timeoutIntervalForRequest, 10)
        XCTAssertEqual(configuration.timeoutIntervalForResource, 10)
        XCTAssertNil(configuration.identifier)
    }

    /// カスタム User-Agent と `protocolClasses` の注入が反映されることを確認します。
    ///
    /// 責務: 引数指定のヘッダとテスト用 `URLProtocol` が設定に反映されることを検証します。
    func testCustomUserAgentAndProtocolClasses() {
        let configuration = VehicleLookupSessionConfiguration.make(
            userAgent: "CustomBot",
            protocolClasses: [VehicleLookupStubbedURLProtocol.self]
        )

        XCTAssertEqual(configuration.httpAdditionalHeaders as? [String: String], ["User-Agent": "CustomBot"])
        XCTAssertEqual(configuration.protocolClasses?.count, 1)
        XCTAssertTrue(configuration.protocolClasses?.first == VehicleLookupStubbedURLProtocol.self)
    }
}
