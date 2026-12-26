import Foundation
import ZD8Domain

/// 数式ラボおよび独自PID編集画面向けに、バイトチップ生成と即時数式プレビュー整形を行う純粋プレゼンテーション型です。
nonisolated struct PIDFormulaEditorPresentation: Equatable, Sendable {
    /// 応答バイト列の1バイト分を表示するためのチップ情報です。
    nonisolated struct ByteChip: Equatable, Identifiable, Sendable {
        /// 0始まりのバイト位置です。
        let id: Int
        /// 数式内で参照する変数名（`A`...`H`）です。
        let variableName: String
        /// 大文字2桁の16進数表記です（例: `"0F"`）。
        let hexText: String
        /// 符号なし8bit整数値（`0...255`）です。
        let decimalValue: UInt8
        /// 設定された必要バイト数に含まれる参照対象バイトかどうかです。
        let isReferenced: Bool
    }

    /// 16進テキスト入力の解析失敗理由です。
    nonisolated enum HexParseError: Error, Equatable, Sendable {
        /// 入力が空です。
        case emptyInput
        /// 16進文字以外の不正な文字が含まれています。
        case invalidCharacter
        /// 16進文字列の桁数が奇数でバイト境界に揃いません。
        case oddHexDigitCount

        /// UI表示用のローカライズキーです。
        var errorKey: String {
            switch self {
            case .emptyInput:
                "pid_explorer.formula.error.empty_hex"
            case .invalidCharacter:
                "pid_explorer.formula.error.invalid_hex_character"
            case .oddHexDigitCount:
                "pid_explorer.formula.error.odd_hex_digits"
            }
        }
    }

    /// 数式プレビューの即時評価・整形結果です。
    nonisolated struct PreviewResult: Equatable, Sendable {
        /// 数式評価から数値化（範囲外警告含む）まで到達できた場合は `true` です。
        let isSuccess: Bool
        /// ロケール整形済みの結果文字列です（評価失敗時は `nil`）。
        let formattedValueText: String?
        /// 評価で得られた有限数値です（評価失敗時は `nil`）。
        let numericValue: Double?
        /// `OBDPIDPayloadDecoder.previewDecode` が返した値判定分類です。
        let valueOutcome: PIDRequestValueOutcome
        /// 定義された最小値〜最大値の範囲外である場合は `true` です。
        let isOutOfRangeWarning: Bool
        /// 失敗または範囲外警告を説明するローカライズキーです。
        let errorKey: String?
        /// 入力バイト列に対応するバイトチップ一覧です。
        let byteChips: [ByteChip]

        /// 未入力時の空プレビュー状態です。
        static let empty = PreviewResult(
            isSuccess: false,
            formattedValueText: nil,
            numericValue: nil,
            valueOutcome: .decodeFailure,
            isOutOfRangeWarning: false,
            errorKey: "pid_explorer.formula.error.empty_hex",
            byteChips: []
        )
    }

    /// 空白・カンマ区切りまたは連続16進文字列（`0x` 接頭辞許容）をバイト列へ変換します。
    ///
    /// 責務: ユーザー手入力またはコピー貼付された16進テキストを厳密に検証し `[UInt8]` を返します。
    /// - Parameter hexText: 入力された16進文字列。
    /// - Returns: パースされたバイト配列、または `HexParseError`。
    static func parseHexBytes(_ hexText: String) -> Result<[UInt8], HexParseError> {
        let stripped = hexText
            .replacingOccurrences(of: "0x", with: "", options: [.caseInsensitive])
            .replacingOccurrences(of: ",", with: " ")
        let compact = stripped.filter { !$0.isWhitespace }
        guard !compact.isEmpty else {
            return .failure(.emptyInput)
        }
        guard compact.count.isMultiple(of: 2) else {
            return .failure(.oddHexDigitCount)
        }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(compact.count / 2)
        var cursor = compact.startIndex
        while cursor < compact.endIndex {
            let next = compact.index(cursor, offsetBy: 2)
            guard let value = UInt8(compact[cursor..<next], radix: 16) else {
                return .failure(.invalidCharacter)
            }
            bytes.append(value)
            cursor = next
        }
        return .success(bytes)
    }

    /// 任意の16進文字列を解析します（空文字の場合は `nil` として成功扱いとします）。
    ///
    /// 責務: 空欄許容の代表Hex入力に対し、空なら `nil`、非空なら厳密パース結果を返します。
    static func parseOptionalHexBytes(_ hexText: String) -> Result<[UInt8]?, HexParseError> {
        let trimmed = hexText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .success(nil)
        }
        return parseHexBytes(trimmed).map { Optional.some($0) }
    }

    /// バイト列を空白区切り大文字16進文字列へ整形します。
    ///
    /// 責務: 生応答バイト配列を等幅エディタ表示用の `"AA BB CC"` 形式へ変換します。
    /// - Parameter bytes: 生応答バイト列。
    /// - Returns: 空白区切り大文字16進表記。
    static func formatHexString(from bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    /// 応答バイト列と必要バイト数から `A`〜`H` 変数ラベル付きバイトチップを生成します。
    ///
    /// 責務: 数式入力時に参照する各バイトの位置・変数名・16進/10進値・参照範囲を可視化用データへ整えます。
    /// - Parameters:
    ///   - bytes: 対象のデータバイト列。
    ///   - requiredByteCount: 宣言された必要バイト数（範囲外は `0` 扱い）。
    /// - Returns: バイト位置順の `ByteChip` 配列。
    static func makeByteChips(from bytes: [UInt8], requiredByteCount: Int?) -> [ByteChip] {
        let variableNames = ["A", "B", "C", "D", "E", "F", "G", "H"]
        let activeCount = max(0, requiredByteCount ?? 0)
        return bytes.enumerated().map { index, byte in
            let name = index < variableNames.count ? variableNames[index] : "B\(index)"
            return ByteChip(
                id: index,
                variableName: name,
                hexText: String(format: "%02X", byte),
                decimalValue: byte,
                isReferenced: index < activeCount
            )
        }
    }

    /// 16進文字列入力からバイト列を解析し、`OBDPIDPayloadDecoder.previewDecode` で即時プレビュー評価を行います。
    ///
    /// 責務: Hex パースエラーと数式評価結果を一貫した `PreviewResult` として返します。
    /// - Parameters:
    ///   - hexText: 16進バイト列テキスト。
    ///   - formula: 評価する制限付き数式文字列。
    ///   - requiredByteCount: 宣言された必要バイト数（`1...8`）。
    ///   - unit: 計算結果の表示単位。
    ///   - minimumValue: 許容最小値（任意）。
    ///   - maximumValue: 許容最大値（任意）。
    ///   - masterSource: 定義の配信元区分。
    ///   - request: 仮サンプルへ付与する OBD 要求識別子。
    ///   - decoder: プレビュー評価を実行するデコーダ。
    ///   - locale: 数値フォーマット用ロケール。
    /// - Returns: バイトチップと評価結果・エラーキーを含む `PreviewResult`。
    static func evaluatePreview(
        hexText: String,
        formula: String,
        requiredByteCount: Int?,
        unit: String,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        masterSource: OBDPIDMasterSource = .bundled,
        request: OBDPIDRequest = OBDPIDRequest(service: 0x22, pid: 0x0000),
        decoder: OBDPIDPayloadDecoder = .init(),
        locale: Locale = .autoupdatingCurrent
    ) -> PreviewResult {
        switch parseHexBytes(hexText) {
        case let .failure(error):
            return PreviewResult(
                isSuccess: false,
                formattedValueText: nil,
                numericValue: nil,
                valueOutcome: .decodeFailure,
                isOutOfRangeWarning: false,
                errorKey: error.errorKey,
                byteChips: []
            )
        case let .success(bytes):
            return evaluatePreview(
                bytes: bytes,
                formula: formula,
                requiredByteCount: requiredByteCount,
                unit: unit,
                minimumValue: minimumValue,
                maximumValue: maximumValue,
                masterSource: masterSource,
                request: request,
                decoder: decoder,
                locale: locale
            )
        }
    }

    /// 確定バイト列に対して `OBDPIDPayloadDecoder.previewDecode` を実行し、整形済みプレビュー結果を返します。
    ///
    /// 責務: 入力妥当性確認・`previewDecode` 実行・範囲外警告・エラーメッセージキー決定を一貫処理します。
    /// - Parameters:
    ///   - bytes: 生データバイト配列。
    ///   - formula: 評価する制限付き数式文字列。
    ///   - requiredByteCount: 宣言された必要バイト数（`1...8`）。
    ///   - unit: 計算結果の表示単位。
    ///   - minimumValue: 許容最小値（任意）。
    ///   - maximumValue: 許容最大値（任意）。
    ///   - masterSource: 定義の配信元区分。
    ///   - request: 仮サンプルへ付与する OBD 要求識別子。
    ///   - decoder: プレビュー評価を実行するデコーダ。
    ///   - locale: 数値フォーマット用ロケール。
    /// - Returns: バイトチップと評価結果・エラーキーを含む `PreviewResult`。
    static func evaluatePreview(
        bytes: [UInt8],
        formula: String,
        requiredByteCount: Int?,
        unit: String,
        minimumValue: Double? = nil,
        maximumValue: Double? = nil,
        masterSource: OBDPIDMasterSource = .bundled,
        request: OBDPIDRequest = OBDPIDRequest(service: 0x22, pid: 0x0000),
        decoder: OBDPIDPayloadDecoder = .init(),
        locale: Locale = .autoupdatingCurrent
    ) -> PreviewResult {
        let chips = makeByteChips(from: bytes, requiredByteCount: requiredByteCount)
        let trimmedFormula = formula.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedFormula.isEmpty else {
            return PreviewResult(
                isSuccess: false,
                formattedValueText: nil,
                numericValue: nil,
                valueOutcome: .decodeFailure,
                isOutOfRangeWarning: false,
                errorKey: "pid_explorer.formula.error.empty_formula",
                byteChips: chips
            )
        }
        guard let byteCount = requiredByteCount, (1...8).contains(byteCount) else {
            return PreviewResult(
                isSuccess: false,
                formattedValueText: nil,
                numericValue: nil,
                valueOutcome: .decodeFailure,
                isOutOfRangeWarning: false,
                errorKey: "pid_explorer.formula.error.invalid_byte_count",
                byteChips: chips
            )
        }

        let decoding = decoder.previewDecode(
            bytes: bytes,
            formula: trimmedFormula,
            requiredByteCount: byteCount,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            masterSource: masterSource,
            request: request
        )
        guard let sample = decoding.sample else {
            return PreviewResult(
                isSuccess: false,
                formattedValueText: nil,
                numericValue: nil,
                valueOutcome: decoding.valueOutcome,
                isOutOfRangeWarning: false,
                errorKey: failureErrorKey(formula: trimmedFormula, requiredByteCount: byteCount, bytes: bytes),
                byteChips: chips
            )
        }

        let formatted = formatNumericValue(sample.value, unit: unit, locale: locale)
        let isOutOfRange = decoding.valueOutcome == .invalidValue
        return PreviewResult(
            isSuccess: true,
            formattedValueText: formatted,
            numericValue: sample.value,
            valueOutcome: decoding.valueOutcome,
            isOutOfRangeWarning: isOutOfRange,
            errorKey: isOutOfRange ? "pid_explorer.formula.warning.out_of_range" : nil,
            byteChips: chips
        )
    }

    /// 有限数値を等幅・小数点2桁上限の単位付き文字列へ整形します。
    ///
    /// 責務: ロケールに追従した数値文字列と任意単位を結合します。
    private static func formatNumericValue(_ value: Double, unit: String, locale: Locale) -> String {
        let numberText = value.formatted(.number.precision(.fractionLength(0...2)).locale(locale))
        let trimmedUnit = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedUnit.isEmpty ? numberText : "\(numberText) \(trimmedUnit)"
    }

    /// `previewDecode` 失敗時の詳細な数式エラーキーを特定します。
    ///
    /// 責務: `OBDPIDFormulaEvaluator.previewEvaluate` から失敗理由を取り出し、対応するローカライズキーへ変換します。
    private static func failureErrorKey(
        formula: String,
        requiredByteCount: Int,
        bytes: [UInt8]
    ) -> String {
        switch OBDPIDFormulaEvaluator.previewEvaluate(
            formula: formula,
            requiredByteCount: requiredByteCount,
            bytes: bytes
        ) {
        case .success:
            return "pid_explorer.formula.error.invalid_expression"
        case let .failure(error):
            return errorKey(for: error)
        }
    }

    /// `OBDPIDFormulaError` を UI 表示用のローカライズキーへ変換します。
    ///
    /// 責務: バイト不足・未定義変数・ゼロ除算・非有限値・構文エラーを識別可能なキーへマップします。
    private static func errorKey(for error: OBDPIDFormulaError) -> String {
        switch error {
        case .insufficientBytes:
            "pid_explorer.formula.error.insufficient_bytes"
        case .unavailableVariable:
            "pid_explorer.formula.error.unavailable_variable"
        case .divisionByZero:
            "pid_explorer.formula.error.division_by_zero"
        case .nonFiniteResult:
            "pid_explorer.formula.error.non_finite"
        case .invalidExpression:
            "pid_explorer.formula.error.invalid_expression"
        }
    }

    /// 探索・検証・抽出・遠隔通信に関するドメイン層およびポートエラーを表示用ローカライズキーへ変換します。
    ///
    /// 責務: 型付き失敗を汎用エラーへ潰さず、画面内インラインバナーで識別可能なキーへ解決します。
    static func domainErrorKey(for error: any Error) -> String? {
        switch error {
        case let planError as PIDDiscoverySamplingPlanError:
            return samplingPlanErrorKey(for: planError)
        case let hexError as PIDDiscoverySessionHexError:
            return hexError == .emptyAccountIdentifier
                ? "pid_explorer.error.account_required"
                : "pid_explorer.error.session_unauthorized"
        case let validationError as PIDDefinitionValidationError:
            return validationErrorKey(for: validationError)
        case let remoteError as CommunityPIDSubmissionRemoteError:
            if case .rateLimited = remoteError {
                return "pid_explorer.error.rate_limited"
            }
            return "pid_explorer.error.sync_failed"
        default:
            return nil
        }
    }

    /// サンプリング計画検証エラーを表示用ローカライズキーへ変換します。
    ///
    /// 責務: 空選択・16件上限・PID範囲・ヘッダー不正を識別可能なエラーキーへ分類します。
    private static func samplingPlanErrorKey(for error: PIDDiscoverySamplingPlanError) -> String {
        switch error {
        case .emptySelection:
            "pid_explorer.error.selection_empty"
        case .selectionLimitExceeded:
            "pid_explorer.error.selection_limit_exceeded"
        case .duplicateTarget:
            "pid_explorer.error.duplicate_sampling_target"
        case .unsupportedService, .invalidPIDRange:
            "pid_explorer.error.invalid_pid_format"
        case .invalidHeader, .invalidResponseHeader, .invalidHeaderCombination:
            "pid_explorer.error.invalid_header_format"
        }
    }

    /// PID定義バリデーションエラーを表示用ローカライズキーへ変換します。
    ///
    /// 責務: 基本仕様・数式・テキスト系エラーをキーへ分類し、投稿・公開制約系は補助関数へ委譲します。
    private static func validationErrorKey(for error: PIDDefinitionValidationError) -> String {
        switch error {
        case .unsupportedService, .invalidPIDRange:
            "pid_explorer.error.invalid_pid_format"
        case .invalidHeader, .invalidResponseHeader, .incompleteVehicleSpecificIdentity,
             .invalidVehicleModelCode, .invalidServiceHeaderCombination:
            "pid_explorer.error.invalid_header_format"
        case .invalidFormulaContract, .invalidUnit, .invalidFormulaSyntax, .unitContractMismatch:
            "pid_explorer.error.invalid_formula"
        case .invalidValueRange, .invalidModelYearRange, .invalidRevision:
            "pid_explorer.error.invalid_value_range"
        case .invalidSubmissionText, .invalidKeyFormat, .invalidVINPrefix:
            "pid_explorer.error.invalid_text"
        default:
            submissionValidationErrorKey(for: error)
        }
    }

    /// 投稿・公開マスタ固有のバリデーションエラーを表示用ローカライズキーへ変換します。
    ///
    /// 責務: 外部DB転載・同意欠落・標準PID禁止・ローカルURI禁止・その他整合エラーを分類します。
    private static func submissionValidationErrorKey(for error: PIDDefinitionValidationError) -> String {
        switch error {
        case .prohibitedExternalReference:
            "pid_explorer.error.prohibited_external_reference"
        case .missingLicenseAttestation:
            "pid_explorer.submission.error.license_required"
        case .standardPIDNotAllowedInCommunitySubmission, .standardPIDNotAllowedInPublicMaster:
            "pid_explorer.submission.error.standard_pid_prohibited"
        case .localSourceURINotAllowedInPublicOrSubmission, .invalidSourceURI:
            "pid_explorer.submission.error.local_uri_prohibited"
        default:
            "pid_explorer.error.save_failed"
        }
    }
}
