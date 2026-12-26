import XCTest
@testable import ZD8Domain

/// `PIDPromotionEligibilityPolicy` の公式マスタ昇格適格性判定と MF-10 契約強制を検証します。
final class PIDPromotionEligibilityPolicyTests: XCTestCase {
    private let policy = PIDPromotionEligibilityPolicy()
    private let baseNow = Date(timeIntervalSince1970: 1_750_000_000)

    /// 全要件を満たす投稿が `.verified`・`.cloudkitPublic`・`.communityApproved` へ昇格することを検証します。
    ///
    /// 責務: `promotedRevision` の反映および元 `.officialAdmin` 保持と `.localCustom` の `.communityApproved` 変換を確認します。
    func testPromotesValidCommunitySubmissionAndPreservesOfficialAdminOrigin() throws {
        let localSubmission = makeSubmission(
            verificationStatus: .experimental,
            originKind: .localCustom,
            promotedRevision: 7
        )
        let promoted = try policy.evaluatePromotion(
            submission: localSubmission,
            reliabilityScore: makeScore(grade: .high),
            isAdminApproved: true
        )
        XCTAssertEqual(promoted.verificationStatus, .verified)
        XCTAssertEqual(promoted.masterSource, .cloudkitPublic)
        XCTAssertEqual(promoted.originKind, .communityApproved)
        XCTAssertEqual(promoted.revision, 7)

        let adminSubmission = makeSubmission(
            verificationStatus: .experimental,
            originKind: .officialAdmin,
            promotedRevision: nil
        )
        let promotedAdmin = try policy.evaluatePromotion(
            submission: adminSubmission,
            reliabilityScore: makeScore(grade: .high),
            isAdminApproved: true
        )
        XCTAssertEqual(promotedAdmin.originKind, .officialAdmin)
        XCTAssertEqual(promotedAdmin.revision, adminSubmission.definition.revision)
        XCTAssertEqual(promotedAdmin.verificationStatus, .verified)
        XCTAssertEqual(promotedAdmin.masterSource, .cloudkitPublic)
    }

    /// `.verified` 公開マスタ再検証および Service 別 PID 範囲制約（MF-10 / C-4）の拒否を検証します。
    ///
    /// 責務: `0x01`/`0x21` の 1バイト超過、書込 Service、標準PID、ローカル予約 URI、`.experimental` 由来の単位不整合を遮断することを確認します。
    func testRejectsInvalidPublicMasterDefinitionsAndServicePIDRange() {
        let bad01Range = makeSubmission(service: 0x01, pid: 0x100, header: nil, modelCode: nil)
        XCTAssertThrowsError(try evaluate(bad01Range)) {
            XCTAssertEqual($0 as? PIDPromotionEligibilityError, .invalidServicePIDRange(service: 0x01, pid: 0x100))
        }

        let bad21Range = makeSubmission(service: 0x21, pid: 0x100)
        XCTAssertThrowsError(try evaluate(bad21Range)) {
            XCTAssertEqual($0 as? PIDPromotionEligibilityError, .invalidServicePIDRange(service: 0x21, pid: 0x100))
        }

        let standard01 = makeSubmission(service: 0x01, pid: 0x0C, header: nil, modelCode: nil)
        XCTAssertThrowsError(try evaluate(standard01)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(.standardPIDNotAllowedInPublicMaster)
            )
        }

        let writeService = makeSubmission(service: 0x2E, pid: 0x1029)
        XCTAssertThrowsError(try evaluate(writeService)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(.unsupportedService(0x2E))
            )
        }

        let localURI = makeSubmission(sourceURI: CustomOBDPIDDefinition.defaultLocalSourceURI)
        XCTAssertThrowsError(try evaluate(localURI)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(.localSourceURINotAllowedInPublicOrSubmission)
            )
        }

        // 元は .experimental で通過していた矛盾単位が、昇格時の .verified 再検証で拒否される（MF-10）
        let experimentalMismatch = makeSubmission(
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            formula: "s16(A, B)",
            bytes: 2,
            unit: "raw",
            verificationStatus: .experimental
        )
        XCTAssertThrowsError(try evaluate(experimentalMismatch)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(
                    .unitContractMismatch(metricKey: "steering_angle", expectedUnit: "°", actualUnit: "raw")
                )
            )
        }
    }

    /// `canonicalMetricKey` 必須契約および `CanonicalMetricCatalog` 単位契約（MF-10）を検証します。
    ///
    /// 責務: `nil`・空文字・未知キー・非デコード定義での単位不一致がすべて拒否されることを確認します。
    func testCanonicalMetricContractValidation() throws {
        let nilKey = makeSubmission(canonicalMetricKey: nil)
        XCTAssertThrowsError(try evaluate(nilKey)) {
            XCTAssertEqual($0 as? PIDPromotionEligibilityError, .missingCanonicalMetricKey)
        }

        let blankKey = makeSubmission(canonicalMetricKey: "   ")
        XCTAssertThrowsError(try evaluate(blankKey)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(.invalidKeyFormat("   "))
            )
        }

        let unknownKey = makeSubmission(canonicalMetricKey: "custom_unknown_metric", unit: "°")
        XCTAssertThrowsError(try evaluate(unknownKey)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .unknownCanonicalMetricKey("custom_unknown_metric")
            )
        }

        // formula: nil の場合 validatePublicMaster は単位契約をバイパスするが、昇格契約では拒否必須
        let nonDecodableMismatch = makeSubmission(
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            formula: nil,
            bytes: nil,
            unit: "raw",
            min: nil,
            max: nil
        )
        XCTAssertThrowsError(try evaluate(nonDecodableMismatch)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .canonicalUnitContractMismatch(metricKey: "steering_angle", expectedUnit: "°", actualUnit: "raw")
            )
        }

        let matched = makeSubmission(
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            formula: "A - 40",
            bytes: 1,
            unit: CanonicalMetricUnit.celsius
        )
        let promoted = try evaluate(matched)
        XCTAssertEqual(promoted.unit, CanonicalMetricUnit.celsius)
    }

    /// 信頼性グレード不足（`.high` 以外）および管理者未承認が拒否されることを検証します。
    ///
    /// 責務: `.insufficient` / `.low` / `.medium` と `isAdminApproved == false` が適切に拒否されることを確認します。
    func testRejectsInsufficientReliabilityGradeAndMissingAdminApproval() {
        let validSubmission = makeSubmission()

        for grade in [PIDReliabilityGrade.insufficient, .low, .medium] {
            XCTAssertThrowsError(
                try policy.evaluatePromotion(
                    submission: validSubmission,
                    reliabilityScore: makeScore(grade: grade),
                    isAdminApproved: true
                )
            ) {
                XCTAssertEqual($0 as? PIDPromotionEligibilityError, .insufficientReliabilityGrade(grade))
            }
        }

        XCTAssertThrowsError(
            try policy.evaluatePromotion(
                submission: validSubmission,
                reliabilityScore: makeScore(grade: .high),
                isAdminApproved: false
            )
        ) {
            XCTAssertEqual($0 as? PIDPromotionEligibilityError, .adminApprovalRequired)
        }
    }

    /// ライセンス同意証跡欠落・投稿テキスト違反・禁止外部DB参照パターン（MF-10 / NS-5）を検証します。
    ///
    /// 責務: 同意日時/バージョン不備、表示名/メモ長さ・制御文字、禁止パターン検出と通常語許容を確認します。
    func testRejectsMissingLicenseInvalidTextsAndProhibitedReferences() throws {
        let noDate = makeSubmission(licenseAttestedAt: nil)
        XCTAssertThrowsError(try evaluate(noDate)) {
            XCTAssertEqual($0 as? PIDPromotionEligibilityError, .missingLicenseAttestation)
        }

        let oldVersion = makeSubmission(licenseVersion: "v0", licenseAttestedAt: baseNow)
        XCTAssertThrowsError(try evaluate(oldVersion)) {
            XCTAssertEqual($0 as? PIDPromotionEligibilityError, .missingLicenseAttestation)
        }

        let badDisplayNames = ["", "   ", "Bad\nName", String(repeating: "A", count: 65)]
        for name in badDisplayNames {
            let sub = makeSubmission(displayName: name)
            XCTAssertThrowsError(try evaluate(sub)) {
                XCTAssertEqual($0 as? PIDPromotionEligibilityError, .invalidSubmissionText(field: "displayName"))
            }
        }

        let badNotes = ["Line1\nLine2", String(repeating: "N", count: 281)]
        for note in badNotes {
            let sub = makeSubmission(notes: note)
            XCTAssertThrowsError(try evaluate(sub)) {
                XCTAssertEqual($0 as? PIDPromotionEligibilityError, .invalidSubmissionText(field: "notes"))
            }
        }

        // 境界長（displayName 64字、notes 280字）は通過
        let boundaryTexts = makeSubmission(
            displayName: String(repeating: "A", count: 64),
            notes: String(repeating: "N", count: 280)
        )
        XCTAssertNoThrow(try evaluate(boundaryTexts))

        // 禁止パターン（displayName / notes / sourceURI / nameKey）
        let prohibitedDisplay = makeSubmission(displayName: "Copied from OBDb")
        XCTAssertThrowsError(try evaluate(prohibitedDisplay)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .prohibitedExternalReference(field: "displayName", pattern: #"\bobdb\b"#)
            )
        }

        let prohibitedNotes = makeSubmission(notes: "Ref: https://raw.githubusercontent.com/obdb/data")
        XCTAssertThrowsError(try evaluate(prohibitedNotes)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .prohibitedExternalReference(field: "notes", pattern: #"raw\.githubusercontent\.com/obdb"#)
            )
        }

        let prohibitedGitHubNotes = makeSubmission(notes: "See github.com/obdb for table")
        XCTAssertThrowsError(try evaluate(prohibitedGitHubNotes)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .prohibitedExternalReference(field: "notes", pattern: #"github\.com/obdb"#)
            )
        }

        let prohibitedURI = makeSubmission(sourceURI: "https://obdb.org/pids/123")
        XCTAssertThrowsError(try evaluate(prohibitedURI)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(.prohibitedExternalReference(field: "sourceURI", pattern: #"obdb\.org"#))
            )
        }

        let prohibitedKey = makeSubmission(nameKey: "obd.pid.obdb.steering")
        XCTAssertThrowsError(try evaluate(prohibitedKey)) {
            XCTAssertEqual(
                $0 as? PIDPromotionEligibilityError,
                .invalidPublicMasterDefinition(.prohibitedExternalReference(field: "nameKey", pattern: #"\bobdb\b"#))
            )
        }

        // 単語境界外の部分一致は誤検知しない
        let nonMatching = makeSubmission(displayName: "Autobahn Cruise", notes: "Verified on mobdbase bench")
        XCTAssertNoThrow(try evaluate(nonMatching))
    }

    private func evaluate(_ submission: CommunityPIDSubmission) throws -> OBDPIDDefinition {
        try policy.evaluatePromotion(
            submission: submission,
            reliabilityScore: makeScore(grade: .high),
            isAdminApproved: true
        )
    }

    private func makeScore(grade: PIDReliabilityGrade) -> PIDReliabilityScore {
        PIDReliabilityScore(
            targetFormulaDigest: "sha256:formula-v1",
            normalizedScore: grade == .high ? 0.95 : 0.70,
            failureRate: grade == .high ? 0.05 : 0.20,
            uniqueReporterCount: grade == .insufficient ? 2 : 5,
            referenceMeterVerifiedCount: grade == .high ? 2 : 0,
            totalObservedSampleCount: 50,
            grade: grade,
            evaluatedAt: baseNow
        )
    }

    private func makeSubmission(
        service: UInt8 = 0x22,
        pid: UInt16 = 0x1029,
        header: UInt16? = 0x7B0,
        modelCode: String? = "ZD8",
        canonicalMetricKey: String? = CanonicalMetricKey.steeringAngle.rawValue,
        nameKey: String = "obd.pid.zd8.steering",
        formula: String? = "s16(A, B)",
        bytes: Int? = 2,
        unit: String = CanonicalMetricUnit.degrees,
        min: Double? = -720,
        max: Double? = 720,
        verificationStatus: OBDPIDVerificationStatus = .experimental,
        originKind: OBDPIDOriginKind = .localCustom,
        sourceURI: String = "https://example.com/zd8/steering",
        displayName: String = "Steering Angle",
        notes: String = "Verified on ZD8 AT",
        licenseVersion: String = CommunityPIDSubmission.currentLicenseAttestationVersion,
        licenseAttestedAt: Date? = Date(timeIntervalSince1970: 1_750_000_000),
        promotedRevision: Int? = 2
    ) -> CommunityPIDSubmission {
        let definition = OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: header.map { $0 + 8 },
            vehicleModelCode: modelCode,
            canonicalMetricKey: canonicalMetricKey,
            nameKey: nameKey,
            requiredByteCount: bytes,
            formula: formula,
            unit: unit,
            minimumValue: min,
            maximumValue: max,
            verificationStatus: verificationStatus,
            masterSource: .cloudkitPublic,
            sourceURI: sourceURI,
            revision: 1,
            originKind: originKind
        )
        return CommunityPIDSubmission(
            submissionDigest: "digest-\(service)-\(pid)",
            reporterFingerprint: "fp-submitter",
            definition: definition,
            displayName: displayName,
            notes: notes,
            sampleHexPayload: [0x01, 0x02],
            licenseAttestationVersion: licenseVersion,
            licenseAttestedAt: licenseAttestedAt,
            promotedRevision: promotedRevision,
            submittedAt: baseNow
        )
    }
}
