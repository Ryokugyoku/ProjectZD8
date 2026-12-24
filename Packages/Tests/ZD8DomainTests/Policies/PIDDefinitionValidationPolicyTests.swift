import XCTest
@testable import ZD8Domain

/// `PIDDefinitionValidationPolicy` の読取専用制限・3分類ルール・数式・値域・URI検証を検証します。
final class PIDDefinitionValidationPolicyTests: XCTestCase {
    private let policy = PIDDefinitionValidationPolicy()

    /// 正常な車種専用定義および実験的（`formula: nil`）定義が通過することを検証します。
    ///
    /// 責務: `validate` と `validatePublicMaster` の双方で有効な定義が受理されることを確認します。
    func testAcceptsValidVerifiedAndExperimentalPublicMasterDefinitions() throws {
        let verified = makeSpecific(service: 0x22, pid: 0x1029, formula: "s16(A, B)", bytes: 2, unit: "°")
        try policy.validate(verified)
        try policy.validatePublicMaster(verified)

        let experimental = makeSpecific(
            service: 0x22,
            pid: 0x1024,
            formula: nil,
            bytes: nil,
            unit: "",
            min: nil,
            max: nil
        )
        try policy.validate(experimental)
        try policy.validatePublicMaster(experimental)
    }

    /// 書込系・診断制御UDSサービスが拒否されることを検証します。
    ///
    /// 責務: `0x2E`/`0x31`/`0x2F`/`0x14` が `.unsupportedService` で確実に遮断されることを確認します。
    func testRejectsNonReadOnlyServices() {
        for service in [UInt8(0x2E), 0x31, 0x2F, 0x14] {
            let def = makeSpecific(service: service, pid: 0x1029, formula: "A", bytes: 1, unit: "u")
            XCTAssertThrowsError(try policy.validate(def)) {
                XCTAssertEqual($0 as? PIDDefinitionValidationError, .unsupportedService(service))
            }
        }
    }

    /// Public DB 取り込み時の3分類ルール（標準PIDおよび車種未指定定義の拒否）を検証します。
    ///
    /// 責務: `service == 0x01` および `vehicleModelCode == nil` が Public DB から拒否されることを確認します。
    func testPublicMasterRejectsStandardAndUnscopedDefinitions() {
        let standardDef = OBDPIDDefinition(
            service: 0x01,
            pid: 0x5C,
            nameKey: "obd.pid.01.5C.name",
            requiredByteCount: 1,
            formula: "A - 40",
            unit: "°C",
            minimumValue: -40,
            maximumValue: 215,
            sourceURI: "https://example.com/std",
            revision: 1
        )
        XCTAssertNoThrow(try policy.validate(standardDef))
        XCTAssertThrowsError(try policy.validatePublicMaster(standardDef)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .standardPIDNotAllowedInPublicMaster)
        }

        let service01WithHeader = makeSpecific(service: 0x01, pid: 0x5C, formula: "A - 40", bytes: 1, unit: "°C")
        XCTAssertThrowsError(try policy.validatePublicMaster(service01WithHeader)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .standardPIDNotAllowedInPublicMaster)
        }
    }

    /// CANヘッダー上限、型式コード、数式・値域・URI・キー・改訂番号の不正を検証します。
    ///
    /// 責務: 各フィールドの異常系が対応する `PIDDefinitionValidationError` で拒否されることを確認します。
    func testRejectsInvalidHeaderModelCodeFormulaRangeURIAndRevision() {
        let badHeader = makeSpecific(header: 0x800)
        XCTAssertThrowsError(try policy.validate(badHeader)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidHeader(0x800))
        }

        let badResponseHeader = makeSpecific(responseHeader: 0x800)
        XCTAssertThrowsError(try policy.validate(badResponseHeader)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidResponseHeader(0x800))
        }

        let badModel = makeSpecific(modelCode: "BAD CODE!")
        XCTAssertThrowsError(try policy.validate(badModel)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidVehicleModelCode)
        }

        let badFormula = makeSpecific(formula: "1 / 0", bytes: 1, unit: "u")
        XCTAssertThrowsError(try policy.validate(badFormula)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidFormulaSyntax(.divisionByZero))
        }

        let badRange = makeSpecific(min: 100, max: 50)
        XCTAssertThrowsError(try policy.validate(badRange)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidValueRange)
        }

        let badURI = makeSpecific(sourceURI: "http://insecure.example.com")
        XCTAssertThrowsError(try policy.validate(badURI)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidSourceURI)
        }

        let badKey = makeSpecific(nameKey: "bad key with space")
        XCTAssertThrowsError(try policy.validate(badKey)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidKeyFormat("bad key with space"))
        }

        let badRevision = makeSpecific(revision: 0)
        XCTAssertThrowsError(try policy.validate(badRevision)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidRevision)
        }
    }

    /// `vinPrefix` と `unit` の長さ・文字種・制御文字制限および年式/スコープ整合を検証します。
    ///
    /// 責務: `vinPrefix`（ASCII英数字1〜17文字）と `unit`（最大32文字・制御文字禁止）の境界が守られることを確認します。
    func testValidateVINPrefixUnitAndVehicleScopeBoundaries() throws {
        let validBoundary = makeSpecific(
            canonicalMetricKey: nil,
            vinPrefix: "JF1ZD8A11P9000001",
            unit: String(repeating: "u", count: 32)
        )
        try policy.validatePublicMaster(validBoundary)

        for badVIN in ["JF1-ZD8", " JF1ZD", String(repeating: "A", count: 18), "JF1\nZD"] {
            let def = makeSpecific(vinPrefix: badVIN)
            XCTAssertThrowsError(try policy.validate(def)) {
                XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidVINPrefix)
            }
        }

        for badUnit in ["", "   ", String(repeating: "u", count: 33), "deg\nC"] {
            let def = makeSpecific(unit: badUnit)
            XCTAssertThrowsError(try policy.validate(def)) {
                XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidUnit)
            }
        }

        let missingModelCode = makeSpecific(header: 0x7B0, modelCode: nil)
        XCTAssertThrowsError(try policy.validate(missingModelCode)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .incompleteVehicleSpecificIdentity)
        }

        let reversedYears = makeSpecific(modelYearFrom: 2025, modelYearTo: 2022)
        XCTAssertThrowsError(try policy.validate(reversedYears)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidModelYearRange)
        }
    }

    /// 検証済みかつデコード可能な共通指標定義の単位契約と `.experimental` バイパス・安全制限継続を検証します。
    ///
    /// 責務: `.verified` 時は不一致単位を拒否し、`.experimental` 時は単位契約のみバイパスして書込み遮断と11bitヘッダー上限を維持することを確認します。
    func testCanonicalUnitContractAndExperimentalBypassWithSafetyChecks() throws {
        // 1. .verified && isDecodable && canonicalMetricKey != nil で不一致単位は拒否
        let mismatch = makeSpecific(
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            formula: "s16(A, B)",
            bytes: 2,
            unit: "raw",
            verificationStatus: .verified
        )
        XCTAssertThrowsError(try policy.validate(mismatch)) {
            XCTAssertEqual(
                $0 as? PIDDefinitionValidationError,
                .unitContractMismatch(metricKey: "steering_angle", expectedUnit: "°", actualUnit: "raw")
            )
        }

        // 2. カタログ期待単位に一致する場合は許可、未登録キーはバイパス
        let matched = makeSpecific(
            canonicalMetricKey: CanonicalMetricKey.atFluidTemperature.rawValue,
            formula: "A - 40",
            bytes: 1,
            unit: CanonicalMetricUnit.celsius,
            verificationStatus: .verified
        )
        try policy.validate(matched)

        let unknownKey = makeSpecific(
            canonicalMetricKey: "custom_unregistered_metric",
            formula: "A",
            bytes: 1,
            unit: "raw",
            verificationStatus: .verified
        )
        try policy.validate(unknownKey)

        // 3. .experimental では仮単位（"raw" や矛盾単位 "°C"）がバイパスされる
        for provisionalUnit in ["raw", "°C"] {
            let experimental = makeSpecific(
                canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
                formula: "s16(A, B)",
                bytes: 2,
                unit: provisionalUnit,
                verificationStatus: .experimental
            )
            try policy.validate(experimental)
        }

        // 4. .experimental でも書込み系 Service 遮断・11bit ヘッダー上限は引き続き強制される
        let experimentalWriteService = makeSpecific(
            service: 0x2E,
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            formula: "A",
            bytes: 1,
            unit: "raw",
            verificationStatus: .experimental
        )
        XCTAssertThrowsError(try policy.validate(experimentalWriteService)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .unsupportedService(0x2E))
        }

        let experimentalInvalidHeader = makeSpecific(
            header: 0x800,
            canonicalMetricKey: CanonicalMetricKey.steeringAngle.rawValue,
            formula: "A",
            bytes: 1,
            unit: "raw",
            verificationStatus: .experimental
        )
        XCTAssertThrowsError(try policy.validate(experimentalInvalidHeader)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidHeader(0x800))
        }
    }

    /// 数式契約・値域片側欠落・非有限値・`header` 欠落の異常系を検証します。
    ///
    /// 責務: `requiredByteCount`/`formula` の不整合、`minimumValue`/`maximumValue` の片側欠落や NaN、および `header == nil` を拒否することを確認します。
    func testRejectsIncompleteFormulaContractValueRangeAndMissingHeader() {
        let missingBytes = makeSpecific(formula: "A", bytes: nil, unit: "°")
        XCTAssertThrowsError(try policy.validate(missingBytes)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidFormulaContract)
        }

        let outOfRangeBytes = makeSpecific(formula: "A", bytes: 9, unit: "°")
        XCTAssertThrowsError(try policy.validate(outOfRangeBytes)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidFormulaContract)
        }

        let halfRange = makeSpecific(min: -40, max: nil)
        XCTAssertThrowsError(try policy.validate(halfRange)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidValueRange)
        }

        let nanRange = makeSpecific(min: .nan, max: 100)
        XCTAssertThrowsError(try policy.validate(nanRange)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .invalidValueRange)
        }

        let missingHeader = makeSpecific(header: nil, modelCode: "ZD8")
        XCTAssertThrowsError(try policy.validate(missingHeader)) {
            XCTAssertEqual($0 as? PIDDefinitionValidationError, .incompleteVehicleSpecificIdentity)
        }
    }

    private func makeSpecific(
        service: UInt8 = 0x22,
        pid: UInt16 = 0x1029,
        header: UInt16? = 0x7B0,
        responseHeader: UInt16? = 0x7B8,
        modelCode: String? = "ZD8",
        canonicalMetricKey: String? = "steering_angle",
        modelYearFrom: Int? = nil,
        modelYearTo: Int? = nil,
        vinPrefix: String? = nil,
        nameKey: String = "obd.pid.zd8.steering",
        formula: String? = "s16(A, B)",
        bytes: Int? = 2,
        unit: String = "°",
        min: Double? = -720,
        max: Double? = 720,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        sourceURI: String = "projectzd8://verification/zd8/2026-12-23",
        revision: Int = 2
    ) -> OBDPIDDefinition {
        OBDPIDDefinition(
            service: service,
            pid: pid,
            header: header,
            responseHeader: responseHeader,
            vehicleModelCode: modelCode,
            canonicalMetricKey: canonicalMetricKey,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            vinPrefix: vinPrefix,
            nameKey: nameKey,
            requiredByteCount: bytes,
            formula: formula,
            unit: unit,
            minimumValue: min,
            maximumValue: max,
            verificationStatus: verificationStatus,
            sourceURI: sourceURI,
            revision: revision
        )
    }
}
