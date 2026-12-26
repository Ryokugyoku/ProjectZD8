import XCTest
@testable import ProjectZD8

/// `CommunityPIDReporterFingerprint` がドメイン分離済みの SHA-256 指紋を生成し、`CloudKitAccountFingerprint` と一致しないことを検証します。
final class CommunityPIDReporterFingerprintTests: XCTestCase {
    /// 既知の入力に対して `community-pid-reporter-v1:` 接頭辞付きの SHA-256 小文字16進を返すことを検証します。
    ///
    /// 責務: 既知ベクトルとの一致によりドメイン分離接頭辞と小文字16進変換の正確性を確認します。
    func testKnownInputsProduceDomainSeparatedLowercaseHexDigests() {
        XCTAssertEqual(
            CommunityPIDReporterFingerprint.value(for: "abc"),
            "8a34d70838f81ec5605343d530cd67bfbc527f5af7f1ca24ee1574af9004fd7e"
        )
        XCTAssertEqual(
            CommunityPIDReporterFingerprint.value(for: ""),
            "49f015e9ae6db454ca8b12b93a8a97b61bfd58e27c80a1c557d717485a25603f"
        )
    }

    /// 決定論性・小文字16進64文字形式・異なる入力間の非一致を検証します。
    ///
    /// 責務: 同一アカウント識別子で不変の64文字小文字16進を返し、別アカウントで衝突しないことを確認します。
    func testFingerprintIsDeterministicLowercaseHex64AndDiffersPerAccount() {
        let firstA = CommunityPIDReporterFingerprint.value(for: "apple-account-001")
        let firstB = CommunityPIDReporterFingerprint.value(for: "apple-account-001")
        let second = CommunityPIDReporterFingerprint.value(for: "apple-account-002")

        XCTAssertEqual(firstA, firstB)
        XCTAssertEqual(firstA.count, 64)
        XCTAssertEqual(firstA, firstA.lowercased())
        XCTAssertTrue(firstA.allSatisfy { $0.isASCII && $0.isHexDigit })
        XCTAssertNotEqual(firstA, second)
    }

    /// MF-3：Private DB 用 `CloudKitAccountFingerprint` とは必ず異なる指紋になることを検証します。
    ///
    /// 責務: 公開DBと私的DB間での匿名報告者ID名寄せが不可能であることを保証します。
    func testFingerprintNeverMatchesCloudKitAccountFingerprint() {
        let samples = ["", " ", "abc", "001234.abcdef.5678", "ユーザー-識別子"]
        for sample in samples {
            let communityValue = CommunityPIDReporterFingerprint.value(for: sample)
            let privateValue = CloudKitAccountFingerprint.value(for: sample)

            XCTAssertEqual(communityValue.count, 64)
            XCTAssertNotEqual(communityValue, privateValue)
        }
    }

    /// 空文字や空白文字を含む入力がトリミングされず個別の有効指紋となることを検証します。
    ///
    /// 責務: 空文字・空白文字・前後空白付きの差分が保持され、すべて64文字小文字16進となることを確認します。
    func testEmptyAndWhitespaceInputsProduceDistinctValidHexFingerprints() {
        let empty = CommunityPIDReporterFingerprint.value(for: "")
        let singleSpace = CommunityPIDReporterFingerprint.value(for: " ")
        let multiWhitespace = CommunityPIDReporterFingerprint.value(for: " \n\t ")
        let trimmed = CommunityPIDReporterFingerprint.value(for: "abc")
        let padded = CommunityPIDReporterFingerprint.value(for: " abc ")

        let all = [empty, singleSpace, multiWhitespace, trimmed, padded]
        XCTAssertEqual(Set(all).count, all.count)
        for value in all {
            XCTAssertEqual(value.count, 64)
            XCTAssertEqual(value, value.lowercased())
            XCTAssertTrue(value.allSatisfy { $0.isASCII && $0.isHexDigit })
        }
    }
}
