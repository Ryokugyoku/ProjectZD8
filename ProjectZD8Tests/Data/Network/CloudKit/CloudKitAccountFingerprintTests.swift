import XCTest
@testable import ProjectZD8

/// `CloudKitAccountFingerprint` が識別子の SHA-256 を小文字16進で返すことを検証します。
final class CloudKitAccountFingerprintTests: XCTestCase {
    /// 既知の入力に対して、既知の SHA-256 の小文字16進を返すことを検証します。
    ///
    /// 責務: "abc" と空文字列の標準的なハッシュ値との一致を確認します。
    func testKnownInputsProduceKnownLowercaseHexDigests() {
        XCTAssertEqual(
            CloudKitAccountFingerprint.value(for: "abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
        XCTAssertEqual(
            CloudKitAccountFingerprint.value(for: ""),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    /// 結果が小文字16進の64文字で、入力が違えば値も違うことを検証します。
    ///
    /// 責務: 形式と、別の識別子が別の指紋になることを確認します。
    func testResultIsLowercaseHexOf64CharactersAndDiffersPerInput() {
        let first = CloudKitAccountFingerprint.value(for: "account-1")
        let second = CloudKitAccountFingerprint.value(for: "account-2")

        XCTAssertEqual(first.count, 64)
        XCTAssertEqual(first, first.lowercased())
        XCTAssertTrue(first.allSatisfy { $0.isHexDigit })
        XCTAssertNotEqual(first, second)
    }
}
