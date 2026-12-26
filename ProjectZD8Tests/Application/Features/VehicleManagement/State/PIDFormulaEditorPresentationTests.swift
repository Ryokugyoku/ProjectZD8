import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `PIDFormulaEditorPresentation` のバイトチップ生成・即時数式プレビュー評価・エラーキー変換を検証します。
final class PIDFormulaEditorPresentationTests: XCTestCase {
    private let posixLocale = Locale(identifier: "en_US_POSIX")

    /// 16進文字列パース（区切り・接頭辞・異常系）・任意Hex解析・整形出力を検証します。
    ///
    /// 責務: `parseHexBytes` / `parseOptionalHexBytes` / `formatHexString` の正常系・境界値・エラーキーを確認します。
    func testParseHexBytesOptionalHexAndFormatHexString() {
        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes("0A 1f"), .success([0x0A, 0x1F]))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes("0x0A, 0X1f, ff"), .success([0x0A, 0x1F, 0xFF]))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes("00a5"), .success([0x00, 0xA5]))

        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes(""), .failure(.emptyInput))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes("  0x  "), .failure(.emptyInput))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes("0A1"), .failure(.oddHexDigitCount))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseHexBytes("0G"), .failure(.invalidCharacter))

        XCTAssertEqual(
            PIDFormulaEditorPresentation.HexParseError.emptyInput.errorKey,
            "pid_explorer.formula.error.empty_hex"
        )
        XCTAssertEqual(
            PIDFormulaEditorPresentation.HexParseError.invalidCharacter.errorKey,
            "pid_explorer.formula.error.invalid_hex_character"
        )
        XCTAssertEqual(
            PIDFormulaEditorPresentation.HexParseError.oddHexDigitCount.errorKey,
            "pid_explorer.formula.error.odd_hex_digits"
        )

        XCTAssertEqual(PIDFormulaEditorPresentation.parseOptionalHexBytes("   "), .success(nil))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseOptionalHexBytes(" 0x12,34 "), .success([0x12, 0x34]))
        XCTAssertEqual(PIDFormulaEditorPresentation.parseOptionalHexBytes("ZZ"), .failure(.invalidCharacter))

        XCTAssertEqual(PIDFormulaEditorPresentation.formatHexString(from: [0x00, 0x0F, 0xA5]), "00 0F A5")
        XCTAssertEqual(PIDFormulaEditorPresentation.formatHexString(from: []), "")
    }

    /// バイトチップ生成の変数ラベル（`A`...`H`, `B8`...）・16進/10進値・参照フラグを検証します。
    ///
    /// 責務: `makeByteChips` が必要バイト数・8バイト超・`nil`/負数指定で正しい `ByteChip` 列を返すことを確認します。
    func testMakeByteChipsAssignsVariablesFormattingAndReferencedFlags() {
        let chips = PIDFormulaEditorPresentation.makeByteChips(
            from: [0x05, 0xFF, 0x10, 0x7A],
            requiredByteCount: 2
        )
        XCTAssertEqual(chips.map(\.id), [0, 1, 2, 3])
        XCTAssertEqual(chips.map(\.variableName), ["A", "B", "C", "D"])
        XCTAssertEqual(chips.map(\.hexText), ["05", "FF", "10", "7A"])
        XCTAssertEqual(chips.map(\.decimalValue), [5, 255, 16, 122])
        XCTAssertEqual(chips.map(\.isReferenced), [true, true, false, false])

        let tenBytes = Array(UInt8(0)...UInt8(9))
        let extendedChips = PIDFormulaEditorPresentation.makeByteChips(from: tenBytes, requiredByteCount: 8)
        XCTAssertEqual(extendedChips.map(\.variableName), ["A", "B", "C", "D", "E", "F", "G", "H", "B8", "B9"])
        XCTAssertEqual(extendedChips.filter(\.isReferenced).count, 8)

        let unreferencedNil = PIDFormulaEditorPresentation.makeByteChips(from: [0x01, 0x02], requiredByteCount: nil)
        XCTAssertEqual(unreferencedNil.map(\.isReferenced), [false, false])

        let unreferencedNegative = PIDFormulaEditorPresentation.makeByteChips(from: [0x01, 0x02], requiredByteCount: -1)
        XCTAssertEqual(unreferencedNegative.map(\.isReferenced), [false, false])
    }

    /// `evaluatePreview` の即時数値評価・単位整形・単位なし表記・範囲外警告を検証します。
    ///
    /// 責務: 正常時の数値/単位/バイトチップ出力と、範囲外警告時でも `isSuccess == true` かつ警告キーが付与されることを確認します。
    func testEvaluatePreviewSuccessWithUnitEmptyUnitAndOutOfRangeWarning() {
        XCTAssertFalse(PIDFormulaEditorPresentation.PreviewResult.empty.isSuccess)
        XCTAssertEqual(
            PIDFormulaEditorPresentation.PreviewResult.empty.errorKey,
            "pid_explorer.formula.error.empty_hex"
        )
        XCTAssertTrue(PIDFormulaEditorPresentation.PreviewResult.empty.byteChips.isEmpty)

        let valid = PIDFormulaEditorPresentation.evaluatePreview(
            hexText: "01 00",
            formula: "(A * 256 + B) / 10",
            requiredByteCount: 2,
            unit: "kPa",
            minimumValue: 0,
            maximumValue: 500,
            locale: posixLocale
        )
        XCTAssertTrue(valid.isSuccess)
        XCTAssertEqual(valid.numericValue, 25.6)
        XCTAssertEqual(valid.formattedValueText, "25.6 kPa")
        XCTAssertEqual(valid.valueOutcome, .decodedValid)
        XCTAssertFalse(valid.isOutOfRangeWarning)
        XCTAssertNil(valid.errorKey)
        XCTAssertEqual(valid.byteChips.count, 2)

        let unitlessRounded = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x01],
            formula: "A / 3",
            requiredByteCount: 1,
            unit: "   ",
            locale: posixLocale
        )
        XCTAssertTrue(unitlessRounded.isSuccess)
        XCTAssertEqual(unitlessRounded.formattedValueText, "0.33")

        let outOfRange = PIDFormulaEditorPresentation.evaluatePreview(
            hexText: "FA",
            formula: "A - 40",
            requiredByteCount: 1,
            unit: "°C",
            minimumValue: -40,
            maximumValue: 150,
            locale: posixLocale
        )
        XCTAssertTrue(outOfRange.isSuccess)
        XCTAssertEqual(outOfRange.numericValue, 210)
        XCTAssertEqual(outOfRange.formattedValueText, "210 °C")
        XCTAssertEqual(outOfRange.valueOutcome, .invalidValue)
        XCTAssertTrue(outOfRange.isOutOfRangeWarning)
        XCTAssertEqual(outOfRange.errorKey, "pid_explorer.formula.warning.out_of_range")
    }

    /// 16進不正・空数式・不正バイト数に対する `evaluatePreview` のエラーキー返却を検証します。
    ///
    /// 責務: 入力前処理段階のエラーで `isSuccess == false` と対応するローカライズキーが返ることを確認します。
    func testEvaluatePreviewReturnsErrorKeysForInvalidHexEmptyFormulaAndByteCount() {
        let hexCases: [(String, String)] = [
            ("", "pid_explorer.formula.error.empty_hex"),
            ("0A1", "pid_explorer.formula.error.odd_hex_digits"),
            ("0Z", "pid_explorer.formula.error.invalid_hex_character")
        ]
        for (hexText, expectedKey) in hexCases {
            let result = PIDFormulaEditorPresentation.evaluatePreview(
                hexText: hexText, formula: "A", requiredByteCount: 1, unit: "V", locale: posixLocale
            )
            XCTAssertFalse(result.isSuccess)
            XCTAssertNil(result.formattedValueText)
            XCTAssertNil(result.numericValue)
            XCTAssertEqual(result.valueOutcome, .decodeFailure)
            XCTAssertEqual(result.errorKey, expectedKey)
            XCTAssertTrue(result.byteChips.isEmpty)
        }

        let emptyFormula = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x10], formula: "   ", requiredByteCount: 1, unit: "V", locale: posixLocale
        )
        XCTAssertFalse(emptyFormula.isSuccess)
        XCTAssertEqual(emptyFormula.errorKey, "pid_explorer.formula.error.empty_formula")
        XCTAssertEqual(emptyFormula.byteChips.count, 1)

        for badByteCount in [nil, 0, 9] as [Int?] {
            let result = PIDFormulaEditorPresentation.evaluatePreview(
                bytes: [0x10], formula: "A", requiredByteCount: badByteCount, unit: "V", locale: posixLocale
            )
            XCTAssertFalse(result.isSuccess)
            XCTAssertEqual(result.errorKey, "pid_explorer.formula.error.invalid_byte_count")
        }
    }

    /// バイト不足・未定義変数・ゼロ除算・非有限値・構文エラー時のエラーキー返却を検証します。
    ///
    /// 責務: `OBDPIDFormulaError` の全5種別が識別可能なキーへ変換されることを確認します。
    func testEvaluatePreviewReturnsErrorKeysForFormulaErrorsAndInsufficientBytes() {
        let insufficient = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x10], formula: "A + B", requiredByteCount: 2, unit: "kPa", locale: posixLocale
        )
        XCTAssertFalse(insufficient.isSuccess)
        XCTAssertEqual(insufficient.valueOutcome, .decodeFailure)
        XCTAssertEqual(insufficient.errorKey, "pid_explorer.formula.error.insufficient_bytes")

        let unavailableVar = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x10, 0x20], formula: "A + C", requiredByteCount: 2, unit: "kPa", locale: posixLocale
        )
        XCTAssertFalse(unavailableVar.isSuccess)
        XCTAssertEqual(unavailableVar.errorKey, "pid_explorer.formula.error.unavailable_variable")

        let divByZeroStatic = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x10], formula: "A / 0", requiredByteCount: 1, unit: "V", locale: posixLocale
        )
        XCTAssertFalse(divByZeroStatic.isSuccess)
        XCTAssertEqual(divByZeroStatic.errorKey, "pid_explorer.formula.error.division_by_zero")

        let divByZeroRuntime = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x10, 0x00], formula: "A / B", requiredByteCount: 2, unit: "V", locale: posixLocale
        )
        XCTAssertFalse(divByZeroRuntime.isSuccess)
        XCTAssertEqual(divByZeroRuntime.errorKey, "pid_explorer.formula.error.division_by_zero")

        let nonFinite = PIDFormulaEditorPresentation.evaluatePreview(
            bytes: [0x10], formula: "1e308 * 10 + A", requiredByteCount: 1, unit: "V", locale: posixLocale
        )
        XCTAssertFalse(nonFinite.isSuccess)
        XCTAssertEqual(nonFinite.valueOutcome, .invalidValue)
        XCTAssertEqual(nonFinite.errorKey, "pid_explorer.formula.error.non_finite")

        for badSyntax in ["A + * B", "(A + 1", "unknown(A)", "A $ 1"] {
            let result = PIDFormulaEditorPresentation.evaluatePreview(
                bytes: [0x10], formula: badSyntax, requiredByteCount: 1, unit: "V", locale: posixLocale
            )
            XCTAssertFalse(result.isSuccess)
            XCTAssertEqual(result.errorKey, "pid_explorer.formula.error.invalid_expression")
        }
    }

    /// ドメインエラー（サンプリング計画・セッションHex・PID定義検証・遠隔通信）のキーマッピングを検証します。
    ///
    /// 責務: `domainErrorKey(for:)` が既知の型付きエラーをすべて対応キーへ変換し、未知エラーに `nil` を返すことを確認します。
    func testDomainErrorKeyMapsSamplingPlanHexValidationAndRemoteErrors() {
        struct UnmappedError: Error {}
        let dummyReq = OBDPIDRequest(service: 0x01, pid: 0x05)
        let cases: [(any Error, String?)] = [
            (PIDDiscoverySamplingPlanError.emptySelection, "pid_explorer.error.selection_empty"),
            (PIDDiscoverySamplingPlanError.selectionLimitExceeded(count: 17, maxAllowed: 16),
             "pid_explorer.error.selection_limit_exceeded"),
            (PIDDiscoverySamplingPlanError.duplicateTarget(dummyReq), "pid_explorer.error.duplicate_sampling_target"),
            (PIDDiscoverySamplingPlanError.unsupportedService(0x2E), "pid_explorer.error.invalid_pid_format"),
            (PIDDiscoverySamplingPlanError.invalidPIDRange(service: 0x01, pid: 0x100),
             "pid_explorer.error.invalid_pid_format"),
            (PIDDiscoverySamplingPlanError.invalidHeader(0x800), "pid_explorer.error.invalid_header_format"),
            (PIDDiscoverySamplingPlanError.invalidResponseHeader(0x800), "pid_explorer.error.invalid_header_format"),
            (PIDDiscoverySamplingPlanError.invalidHeaderCombination(service: 0x01, header: 0x7DF, responseHeader: nil),
             "pid_explorer.error.invalid_header_format"),
            (PIDDiscoverySessionHexError.emptyAccountIdentifier, "pid_explorer.error.account_required"),
            (PIDDiscoverySessionHexError.unauthorizedOrMissingSession, "pid_explorer.error.session_unauthorized"),
            (PIDDefinitionValidationError.unsupportedService(0x2E), "pid_explorer.error.invalid_pid_format"),
            (PIDDefinitionValidationError.invalidVehicleModelCode, "pid_explorer.error.invalid_header_format"),
            (PIDDefinitionValidationError.invalidFormulaSyntax(.invalidExpression), "pid_explorer.error.invalid_formula"),
            (PIDDefinitionValidationError.invalidValueRange, "pid_explorer.error.invalid_value_range"),
            (PIDDefinitionValidationError.invalidSubmissionText(field: "notes"), "pid_explorer.error.invalid_text"),
            (PIDDefinitionValidationError.prohibitedExternalReference(field: "notes", pattern: "obdb"),
             "pid_explorer.error.prohibited_external_reference"),
            (PIDDefinitionValidationError.missingLicenseAttestation, "pid_explorer.submission.error.license_required"),
            (PIDDefinitionValidationError.standardPIDNotAllowedInCommunitySubmission,
             "pid_explorer.submission.error.standard_pid_prohibited"),
            (PIDDefinitionValidationError.standardPIDNotAllowedInPublicMaster,
             "pid_explorer.submission.error.standard_pid_prohibited"),
            (PIDDefinitionValidationError.localSourceURINotAllowedInPublicOrSubmission,
             "pid_explorer.submission.error.local_uri_prohibited"),
            (PIDDefinitionValidationError.invalidSourceURI, "pid_explorer.submission.error.local_uri_prohibited"),
            (PIDDefinitionValidationError.customPIDMustBeExperimental, "pid_explorer.error.save_failed"),
            (CommunityPIDSubmissionRemoteError.rateLimited(retryAfterSeconds: 30, errorCode: "limit"),
             "pid_explorer.error.rate_limited"),
            (CommunityPIDSubmissionRemoteError.paginationLimitExceeded, "pid_explorer.error.sync_failed"),
            (CommunityPIDSubmissionRemoteError.invalidRemoteRecord, "pid_explorer.error.sync_failed"),
            (UnmappedError(), nil)
        ]
        for (error, expectedKey) in cases {
            XCTAssertEqual(PIDFormulaEditorPresentation.domainErrorKey(for: error), expectedKey)
        }
    }
}
