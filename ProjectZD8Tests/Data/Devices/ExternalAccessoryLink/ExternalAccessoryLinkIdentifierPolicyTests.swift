#if os(iOS) || os(macOS)
import XCTest
@testable import ProjectZD8

/// `ExternalAccessoryLinkIdentifierPolicy` の識別子検証および正規化境界を検証します。
final class ExternalAccessoryLinkIdentifierPolicyTests: XCTestCase {
    private let policy = ExternalAccessoryLinkIdentifierPolicy()

    /// 正常な識別子および前後空白付き識別子が正規化されて受理されることを検証します。
    ///
    /// 責務: 正常形式とトリミング正規化の境界を確認します。
    func testValidIdentifiersAreAcceptedAndTrimmed() {
        XCTAssertTrue(policy.isValid("external-accessory:42"))
        XCTAssertEqual(policy.validatedIdentifier(from: "external-accessory:42"), "external-accessory:42")

        XCTAssertTrue(policy.isValid("  external-accessory:sha256-abc123 \n\t"))
        XCTAssertEqual(
            policy.validatedIdentifier(from: "  external-accessory:sha256-abc123 \n\t"),
            "external-accessory:sha256-abc123"
        )
    }

    /// 空文字・空白・接頭辞不一致・接頭辞のみの識別子が拒否されることを検証します。
    ///
    /// 責務: 不正識別子の全境界ケースで `isValid == false` かつ `validatedIdentifier == nil` を確認します。
    func testInvalidIdentifiersAreRejected() {
        let invalidInputs = [
            "",
            "   \n\t ",
            "6F1D2C3B-4A59-4E68-8D7C-0123456789AB",
            "classic:42",
            "EXTERNAL-ACCESSORY:42",
            "external-accessory:",
            "external-accessory:   ",
            "external-accessory:\n\t"
        ]

        for input in invalidInputs {
            XCTAssertFalse(policy.isValid(input), "input=\(input)")
            XCTAssertNil(policy.validatedIdentifier(from: input), "input=\(input)")
        }
    }
}
#endif
