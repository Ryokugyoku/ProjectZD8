import Foundation
import XCTest
@testable import ZD8Domain

/// `PIDDefinitionValidationPolicy` の C-4・ローカル独自PID・コミュニティ投稿・NS-5禁止パターンを検証します。
final class PIDDefinitionValidationPolicyCustomTests: XCTestCase {
    private let policy = PIDDefinitionValidationPolicy()

    /// C-4: `0x01`/`0x21` は `0xFF` 上限、`0x22` は `0xFFFF` まで許可されることを検証します。
    ///
    /// 責務: `0x01`/`0x21` の `pid = 0xFF` 許可・`0x100` 拒否、および `0x22` の `0xFFFF` 許可を確認します。
    func testServiceSpecificPIDRangeBoundariesC4() throws {
        let valid01 = makeDefinition(service: 0x01, pid: 0xFF, header: nil, responseHeader: nil, modelCode: nil)
        try policy.validate(valid01)

        let invalid01 = makeDefinition(service: 0x01, pid: 0x100, header: nil, responseHeader: nil, modelCode: nil)
        XCTAssertThrowsError(try policy.validate(invalid01)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidPIDRange(service: 0x01, pid: 0x100))
        }

        let valid21 = makeDefinition(service: 0x21, pid: 0xFF)
        try policy.validate(valid21)
        try policy.validatePublicMaster(valid21)

        let invalid21 = makeDefinition(service: 0x21, pid: 0x100)
        XCTAssertThrowsError(try policy.validate(invalid21)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidPIDRange(service: 0x21, pid: 0x100))
        }

        let valid22Max = makeDefinition(service: 0x22, pid: 0xFFFF)
        try policy.validate(valid22Max)
        try policy.validatePublicMaster(valid22Max)
    }

    /// `validatePublicMaster` の `masterSource` × `originKind` 整合・予約URI拒否を検証します。
    ///
    /// 責務: 許可組合せが通過し、禁止組合せおよびローカル予約 `sourceURI` が拒否されることを確認します。
    func testValidatePublicMasterOriginCombinationsAndLocalURIRestriction() throws {
        try policy.validatePublicMaster(makeDefinition(masterSource: .bundled, originKind: .officialAdmin))
        try policy.validatePublicMaster(makeDefinition(masterSource: .cloudkitPublic, originKind: .officialAdmin))
        try policy.validatePublicMaster(makeDefinition(masterSource: .cloudkitPublic, originKind: .communityApproved))

        let disallowed: [(OBDPIDMasterSource, OBDPIDOriginKind)] = [
            (.bundled, .communityApproved),
            (.bundled, .localCustom),
            (.cloudkitPublic, .localCustom)
        ]
        for (masterSource, originKind) in disallowed {
            let def = makeDefinition(masterSource: masterSource, originKind: originKind)
            XCTAssertThrowsError(try policy.validatePublicMaster(def)) {
                XCTAssertEqual(
                    $0 as? PIDDefinitionValidationError,
                    .invalidMasterSourceOriginCombination(masterSource: masterSource, originKind: originKind)
                )
            }
        }

        let localURIInPublic = makeDefinition(
            masterSource: .cloudkitPublic,
            sourceURI: CustomOBDPIDDefinition.defaultLocalSourceURI,
            originKind: .communityApproved
        )
        XCTAssertThrowsError(try policy.validatePublicMaster(localURIInPublic)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .localSourceURINotAllowedInPublicOrSubmission)
        }
    }

    /// `validateCustomLocal` で正常な `0x01` 標準・`0x21`/`0x22` 車種専用ローカル定義が受理されることを検証します。
    ///
    /// 責務: 予約 `sourceURI`・固定 `nameKey`・`.experimental`・`.localCustom` を持つローカル定義が通過することを確認します。
    func testValidateCustomLocalAcceptsValidStandardAndVehicleSpecific() throws {
        let local01Def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x01,
            pid: 0xFF,
            requiredByteCount: 1,
            formula: "A - 40",
            unit: "°C",
            minimumValue: -40,
            maximumValue: 215
        )
        try policy.validateCustomLocal(makeCustom(definition: local01Def, displayName: "Coolant Custom"))

        let local21Def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x21,
            pid: 0xFF,
            header: 0x7E0,
            vehicleModelCode: "ZD8",
            requiredByteCount: 1,
            formula: "A",
            unit: "kPa",
            minimumValue: 0,
            maximumValue: 255
        )
        try policy.validateCustomLocal(makeCustom(definition: local21Def, displayName: "Mode 21 Custom"))

        let local22Def = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: "ZD8",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720
        )
        try policy.validateCustomLocal(makeCustom(definition: local22Def, displayName: "Steering Custom"))
    }

    /// `validateCustomLocal` が契約違反（`.verified`・非 `.localCustom`・固定 `nameKey` 違反・サービス/ヘッダー不整合）を拒否することを検証します。
    ///
    /// 責務: ローカル独自PIDの各種保護条件違反が対応するエラーで拒否されることを確認します。
    func testValidateCustomLocalRejectsContractViolations() {
        let verifiedDef = makeDefinition(
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            verificationStatus: .verified,
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomLocal(makeCustom(definition: verifiedDef))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .customPIDMustBeExperimental)
        }

        let officialOriginDef = makeDefinition(
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            verificationStatus: .experimental,
            originKind: .officialAdmin
        )
        XCTAssertThrowsError(try policy.validateCustomLocal(makeCustom(definition: officialOriginDef))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidCustomLocalOriginKind(.officialAdmin))
        }

        let wrongNameKeyDef = makeDefinition(
            nameKey: "custom.not.fixed",
            verificationStatus: .experimental,
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomLocal(makeCustom(definition: wrongNameKeyDef))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidCustomLocalNameKey("custom.not.fixed"))
        }

        let service01WithHeader = makeDefinition(
            service: 0x01,
            pid: 0x5C,
            header: 0x7E0,
            modelCode: "ZD8",
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            verificationStatus: .experimental,
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomLocal(makeCustom(definition: service01WithHeader))) {
            XCTAssertEqual(
                $0 as? PIDDefinitionValidationError,
                .invalidServiceHeaderCombination(service: 0x01, header: 0x7E0, vehicleModelCode: "ZD8")
            )
        }

        let service22WithoutModel = makeDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            modelCode: nil,
            nameKey: CustomOBDPIDDefinition.defaultLocalNameKey,
            verificationStatus: .experimental,
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomLocal(makeCustom(definition: service22WithoutModel))) {
            XCTAssertEqual(
                $0 as? PIDDefinitionValidationError,
                .invalidServiceHeaderCombination(service: 0x22, header: 0x7B0, vehicleModelCode: nil)
            )
        }
    }

    /// `validateCustomLocal` の `displayName` / `notes` 長さ境界と制御文字禁止を検証します。
    ///
    /// 責務: `displayName`（1〜64文字）と `notes`（0〜280文字）の境界値および制御文字混入拒否を確認します。
    func testValidateCustomLocalTextBoundaries() throws {
        let baseDef = CustomOBDPIDDefinition.makeLocalOBDPIDDefinition(
            service: 0x22,
            pid: 0x1029,
            header: 0x7B0,
            vehicleModelCode: "ZD8",
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720
        )

        try policy.validateCustomLocal(makeCustom(definition: baseDef, displayName: "A", notes: ""))
        try policy.validateCustomLocal(
            makeCustom(
                definition: baseDef,
                displayName: String(repeating: "a", count: 64),
                notes: String(repeating: "b", count: 280)
            )
        )

        for badName in ["", "   ", String(repeating: "a", count: 65), "Oil\nTemp", "Oil\tTemp"] {
            XCTAssertThrowsError(try policy.validateCustomLocal(makeCustom(definition: baseDef, displayName: badName))) {
                XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidSubmissionText(field: "displayName"))
            }
        }

        for badNotes in [String(repeating: "b", count: 281), "Line1\nLine2", "Null\u{0000}Char"] {
            XCTAssertThrowsError(
                try policy.validateCustomLocal(makeCustom(definition: baseDef, displayName: "Valid", notes: badNotes))
            ) {
                XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidSubmissionText(field: "notes"))
            }
        }
    }

    /// `validateCustomSubmission` の正常系および `0x01`・スコープ・予約URI・同意証跡欠落の拒否を検証します。
    ///
    /// 責務: 車種専用 `.experimental` 定義＋有効同意＋非予約URIのみが投稿受理され、各要件欠落が拒否されることを確認します。
    func testValidateCustomSubmissionRulesAndAttestation() throws {
        let valid21 = makeDefinition(
            service: 0x21,
            pid: 0xFF,
            verificationStatus: .experimental,
            sourceURI: "https://example.com/zd8-mode21",
            originKind: .localCustom
        )
        try policy.validateCustomSubmission(makeSubmission(definition: valid21))

        let valid22 = makeDefinition(
            service: 0x22,
            pid: 0x1029,
            verificationStatus: .experimental,
            sourceURI: "https://example.com/zd8-mode22",
            originKind: .localCustom
        )
        try policy.validateCustomSubmission(makeSubmission(definition: valid22))

        let std01 = makeDefinition(
            service: 0x01,
            pid: 0x5C,
            header: nil,
            responseHeader: nil,
            modelCode: nil,
            verificationStatus: .experimental,
            sourceURI: "https://example.com/std",
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomSubmission(makeSubmission(definition: std01))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .standardPIDNotAllowedInCommunitySubmission)
        }

        let missingHeader = makeDefinition(
            service: 0x22,
            pid: 0x1029,
            header: nil,
            modelCode: "ZD8",
            verificationStatus: .experimental,
            sourceURI: "https://example.com/zd8",
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomSubmission(makeSubmission(definition: missingHeader))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .standardPIDNotAllowedInCommunitySubmission)
        }

        let verified = makeDefinition(
            verificationStatus: .verified,
            sourceURI: "https://example.com/zd8",
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomSubmission(makeSubmission(definition: verified))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .customPIDMustBeExperimental)
        }

        let reservedURI = makeDefinition(
            verificationStatus: .experimental,
            sourceURI: CustomOBDPIDDefinition.defaultLocalSourceURI,
            originKind: .localCustom
        )
        XCTAssertThrowsError(try policy.validateCustomSubmission(makeSubmission(definition: reservedURI))) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .localSourceURINotAllowedInPublicOrSubmission)
        }

        let noAttestationDate = makeSubmission(definition: valid22, attestedAt: nil)
        XCTAssertThrowsError(try policy.validateCustomSubmission(noAttestationDate)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .missingLicenseAttestation)
        }

        let badAttestationVersion = makeSubmission(definition: valid22, attestationVersion: "v0")
        XCTAssertThrowsError(try policy.validateCustomSubmission(badAttestationVersion)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .missingLicenseAttestation)
        }
    }

    /// NS-5: 禁止外部参照パターン（`github.com/OBDb`・`obdb` 単語境界等）の拒否と無関係単語の非誤検知を検証します。
    ///
    /// 責務: `sourceURI`/`displayName`/`notes`/`nameKey` の禁止参照を遮断しつつ、`OBDBLE` 等の無関係単語を誤検知しないことを確認します。
    func testProhibitedExternalReferencesAndNonFalsePositivesNS5() throws {
        let prohibitedCases: [(field: String, sourceURI: String, displayName: String, notes: String, nameKey: String)] = [
            ("sourceURI", "https://github.com/OBDb/Subaru-BRZ", "Oil Temp", "Measured", "obd.pid.custom.local"),
            ("sourceURI", "https://raw.githubusercontent.com/obdb/repo/main/p.json", "Oil Temp", "Measured", "obd.pid.custom.local"),
            ("sourceURI", "https://obdb.org/pids/1029", "Oil Temp", "Measured", "obd.pid.custom.local"),
            ("displayName", "https://example.com/zd8", "OBDb Oil Temp", "Measured", "obd.pid.custom.local"),
            ("notes", "https://example.com/zd8", "Oil Temp", "Referenced from obdb forum", "obd.pid.custom.local"),
            ("nameKey", "https://example.com/zd8", "Oil Temp", "Measured", "custom.obdb.temp")
        ]

        for item in prohibitedCases {
            let def = makeDefinition(
                nameKey: item.nameKey,
                verificationStatus: .experimental,
                sourceURI: item.sourceURI,
                originKind: .localCustom
            )
            let submission = makeSubmission(definition: def, displayName: item.displayName, notes: item.notes)
            XCTAssertThrowsError(try policy.validateCustomSubmission(submission)) { error in
                guard case .prohibitedExternalReference(let field, _) = error as? PIDDefinitionValidationError else {
                    XCTFail("Expected prohibitedExternalReference for \(item.field), got \(error)")
                    return
                }
                XCTAssertEqual(field, item.field)
            }
        }

        let safeDef = makeDefinition(
            nameKey: "obd.pid.custom.local",
            verificationStatus: .experimental,
            sourceURI: "https://example.com/obdble/guide",
            originKind: .localCustom
        )
        let safeSubmission = makeSubmission(
            definition: safeDef,
            displayName: "OBDBLE Oil Temp",
            notes: "Tested with obdbox and subobdbtool adapter"
        )
        try policy.validateCustomSubmission(safeSubmission)
    }

    private func makeDefinition(
        service: UInt8 = 0x22,
        pid: UInt16 = 0x1029,
        header: UInt16? = 0x7B0,
        responseHeader: UInt16? = 0x7B8,
        modelCode: String? = "ZD8",
        nameKey: String = "obd.pid.custom.local",
        verificationStatus: OBDPIDVerificationStatus = .verified,
        masterSource: OBDPIDMasterSource = .bundled,
        sourceURI: String = "https://example.com/zd8",
        originKind: OBDPIDOriginKind = .officialAdmin
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: modelCode,
            nameKey: nameKey,
            requiredByteCount: 2,
            formula: "s16(A, B)",
            unit: "°",
            minimumValue: -720,
            maximumValue: 720,
            verificationStatus: verificationStatus,
            masterSource: masterSource,
            sourceURI: sourceURI,
            revision: 1,
            originKind: originKind
        )
    }

    private func makeCustom(
        definition: OBDPIDDefinition,
        displayName: String = "Custom PID",
        notes: String = ""
    ) -> CustomOBDPIDDefinition {
        CustomOBDPIDDefinition(
            accountIdentifier: "acc-001",
            definition: definition,
            displayName: displayName,
            notes: notes
        )
    }

    private func makeSubmission(
        definition: OBDPIDDefinition,
        displayName: String = "Custom PID",
        notes: String = "Observed on実車",
        attestationVersion: String = "v1",
        attestedAt: Date? = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> CommunityPIDSubmission {
        CommunityPIDSubmission(
            submissionDigest: "digest-1",
            reporterFingerprint: "fp-1",
            definition: definition,
            displayName: displayName,
            notes: notes,
            licenseAttestationVersion: attestationVersion,
            licenseAttestedAt: attestedAt
        )
    }
}
