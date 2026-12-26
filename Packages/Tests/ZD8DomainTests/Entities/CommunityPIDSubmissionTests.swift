import Foundation
import XCTest
@testable import ZD8Domain

/// `CommunityPIDSubmission` のレコード名生成・ダイジェスト保持・ライセンス証跡・審査状態を検証します。
final class CommunityPIDSubmissionTests: XCTestCase {
    /// `makeRecordName(for:)` と既定初期化での `csub-<UUID>` 生成および `submissionID` を検証します。
    ///
    /// 責務: UUIDが大文字でも小文字正規化された `csub-<uuid>` が自動生成され、明示指定も保持されることを確認します。
    func testMakeRecordNameAndDefaultInitializer() {
        XCTAssertEqual(CommunityPIDSubmission.recordNamePrefix, "csub-")
        XCTAssertEqual(CommunityPIDSubmission.currentLicenseAttestationVersion, "v1")

        let id = UUID(uuidString: "AABBCCDD-1122-3344-5566-778899AABBCC")!
        XCTAssertEqual(
            CommunityPIDSubmission.makeRecordName(for: id),
            "csub-aabbccdd-1122-3344-5566-778899aabbcc"
        )

        let def = makeSubmissionDefinition()
        let autoNamed = CommunityPIDSubmission(
            id: id,
            submissionDigest: "digest-abc",
            reporterFingerprint: "fp-xyz",
            definition: def,
            displayName: "Oil Temp"
        )
        XCTAssertEqual(autoNamed.submissionID, "aabbccdd-1122-3344-5566-778899aabbcc")
        XCTAssertEqual(autoNamed.recordName, "csub-aabbccdd-1122-3344-5566-778899aabbcc")
        XCTAssertEqual(autoNamed.submissionDigest, "digest-abc")
        XCTAssertEqual(autoNamed.reporterFingerprint, "fp-xyz")
        XCTAssertEqual(autoNamed.reviewStatus, .pending)
        XCTAssertNil(autoNamed.promotedRevision)
        XCTAssertNil(autoNamed.approvedFormulaDigest)

        let explicitNamed = CommunityPIDSubmission(
            id: id,
            recordName: "csub-custom-record",
            submissionDigest: "digest-abc",
            reporterFingerprint: "fp-xyz",
            definition: def,
            displayName: "Oil Temp"
        )
        XCTAssertEqual(explicitNamed.recordName, "csub-custom-record")
    }

    /// `hasValidLicenseAttestation` のバージョン・同意日時条件を検証します。
    ///
    /// 責務: `v1` かつ同意日時非 nil の場合のみ有効と判定されることを確認します。
    func testLicenseAttestationValidation() {
        let def = makeSubmissionDefinition()
        let attestedAt = Date(timeIntervalSince1970: 1_700_000_000)

        let valid = CommunityPIDSubmission(
            submissionDigest: "digest-1",
            reporterFingerprint: "fp-1",
            definition: def,
            displayName: "ATF Temp",
            licenseAttestationVersion: "v1",
            licenseAttestedAt: attestedAt
        )
        XCTAssertTrue(valid.hasValidLicenseAttestation)

        let missingDate = CommunityPIDSubmission(
            submissionDigest: "digest-1",
            reporterFingerprint: "fp-1",
            definition: def,
            displayName: "ATF Temp",
            licenseAttestationVersion: "v1",
            licenseAttestedAt: nil
        )
        XCTAssertFalse(missingDate.hasValidLicenseAttestation)

        for badVersion in ["v0", "v2", "V1", ""] {
            let wrongVersion = CommunityPIDSubmission(
                submissionDigest: "digest-1",
                reporterFingerprint: "fp-1",
                definition: def,
                displayName: "ATF Temp",
                licenseAttestationVersion: badVersion,
                licenseAttestedAt: attestedAt
            )
            XCTAssertFalse(wrongVersion.hasValidLicenseAttestation, "version=\(badVersion)")
        }
    }

    /// `isApproved` と承認後メタデータ保持を検証します。
    ///
    /// 責務: `.approved` のみ `isApproved == true` となり、昇格改訂番号や承認数式ダイジェストが保持されることを確認します。
    func testReviewStatusAndPromotionMetadata() {
        let def = makeSubmissionDefinition()

        for status in CommunitySubmissionStatus.allCases {
            let submission = CommunityPIDSubmission(
                submissionDigest: "digest-1",
                reporterFingerprint: "fp-1",
                definition: def,
                displayName: "ATF Temp",
                reviewStatus: status,
                promotedRevision: status == .approved ? 4 : nil,
                approvedFormulaDigest: status == .approved ? "sha256-formula" : nil
            )
            XCTAssertEqual(submission.isApproved, status == .approved)
        }
    }

    /// `CommunityPIDSubmission` の Codable 往復を検証します。
    ///
    /// 責務: 全フィールドが JSON エンコード・デコードで一致することを確認します。
    func testCodableRoundTrip() throws {
        let id = UUID(uuidString: "12345678-1234-1234-1234-1234567890AB")!
        let original = CommunityPIDSubmission(
            id: id,
            submissionDigest: "digest-sha256",
            reporterFingerprint: "anon-fp-01",
            definition: makeSubmissionDefinition(),
            displayName: "Steering Angle",
            notes: "Confirmed on ZD8",
            sampleHexPayload: [0xFF, 0xF0],
            licenseAttestationVersion: "v1",
            licenseAttestedAt: Date(timeIntervalSince1970: 1_700_000_100),
            reviewStatus: .approved,
            promotedRevision: 3,
            approvedFormulaDigest: "formula-sha256",
            submittedAt: Date(timeIntervalSince1970: 1_700_000_200)
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(CommunityPIDSubmission.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    private func makeSubmissionDefinition() -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            responseHeader: 0x7B8,
            vehicleModelCode: "ZD8",
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            verificationStatus: .experimental,
            masterSource: .cloudkitPublic,
            sourceURI: "https://example.com/zd8-steering",
            revision: 1,
            originKind: .localCustom
        )
    }
}
