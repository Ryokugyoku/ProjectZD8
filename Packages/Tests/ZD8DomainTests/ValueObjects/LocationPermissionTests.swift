import XCTest
@testable import ZD8Domain

/// `LocationPermission` の定数を検証します。
final class LocationPermissionTests: XCTestCase {
    /// 責務: `unsupportedPlatform` が専用の段階で、正確な位置ではないことを確かめます。
    func testUnsupportedPlatformPermission() {
        XCTAssertEqual(LocationPermission.unsupportedPlatform.level, .unsupportedPlatform)
        XCTAssertFalse(LocationPermission.unsupportedPlatform.isPreciseAccuracy)
    }
}
