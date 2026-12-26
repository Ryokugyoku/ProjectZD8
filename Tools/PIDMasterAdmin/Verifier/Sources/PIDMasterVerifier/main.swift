import CryptoKit
import Foundation
import ZD8Domain

/// JSON 値を型安全に保持し、整数・浮動小数点数の区別を維持する汎用表現です。
private enum JSONValue: Sendable {
    case object([String: JSONValue])
    case array([JSONValue])
    case string(String)
    case int(Int64)
    case double(Double)
    case bool(Bool)
    case null

    /// `JSONSerialization` の出力値から整数・浮動小数点数・真偽値の区別を保ったまま変換します。
    ///
    /// 責務: `NSNumber` の `CFBoolean` / `objCType` を検査し、Python `json` と同じ数値型区別を維持します。
    static func from(_ raw: Any) -> JSONValue {
        if raw is NSNull { return .null }
        if let dict = raw as? [String: Any] {
            return .object(dict.mapValues(from))
        }
        if let array = raw as? [Any] {
            return .array(array.map(from))
        }
        if let text = raw as? String { return .string(text) }
        if let number = raw as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            let typeChar = UnicodeScalar(UInt8(bitPattern: number.objCType.pointee))
            if typeChar == "f" || typeChar == "d" {
                return .double(number.doubleValue)
            }
            return .int(number.int64Value)
        }
        return .null
    }

    /// 文字列値を取り出します。
    var stringValue: String? {
        guard case let .string(text) = self else { return nil }
        return text
    }

    /// 前後空白を除去して非空の文字列のみ返します。
    var nonEmptyString: String? {
        guard let text = stringValue else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 厳密な整数値を取り出します。
    var intValue: Int? {
        guard case let .int(integer) = self else { return nil }
        return Int(exactly: integer)
    }

    /// 浮動小数点数または整数を `Double` として取り出します。
    var doubleValue: Double? {
        switch self {
        case let .double(value): value
        case let .int(value): Double(value)
        default: nil
        }
    }

    /// オブジェクト辞書を取り出します。
    var objectValue: [String: JSONValue]? {
        guard case let .object(dict) = self else { return nil }
        return dict
    }

    /// 配列を取り出します。
    var arrayValue: [JSONValue]? {
        guard case let .array(items) = self else { return nil }
        return items
    }

    /// 真偽値を取り出します。
    var boolValue: Bool? {
        guard case let .bool(flag) = self else { return nil }
        return flag
    }
}

/// `pid_master_admin.py` から標準入力経由で受け取る検証リクエストです。
private struct VerifierRequest: Sendable {
    let submission: [String: JSONValue]
    let reports: [[String: JSONValue]]
    let isAdminApproved: Bool
    let referenceNow: String?
}

/// 昇格適格時に返す公式マスタ用メタデータです。
private struct PromotedDefinitionOutput: Encodable, Sendable {
    let recordName: String
    let definitionKey: String
    let approvedFormulaDigest: String
}

/// `pid_master_admin.py` へ標準出力経由で返す検証レスポンスです。
private struct VerifierResponse: Encodable, Sendable {
    let eligible: Bool
    let submissionValid: Bool
    let errors: [String]
    let reliabilityScore: PIDReliabilityScore?
    let promotedDefinition: PromotedDefinitionOutput?
}

/// 入力 JSON からドメイン型への変換時に発生する構造エラーです。
private enum VerifierMappingError: Error, Sendable {
    case missingRequiredField(String)
    case invalidFieldValue(String)
}

/// `ZD8Domain` の検証・信頼性スコア・昇格適格性ポリシーを実行する軽量 CLI です。
private enum PIDMasterVerifierCLI {
    /// 標準入力から JSON を読み込み、評価結果 JSON を標準出力へ書き出します。
    ///
    /// 責務: 入出力シリアライズとエラー時終了コード制御を一元管理します。
    static func run() {
        do {
            let inputData = try FileHandle.standardInput.readToEnd() ?? Data()
            let jsonObject = try JSONSerialization.jsonObject(with: inputData)
            guard let root = JSONValue.from(jsonObject).objectValue,
                  let submission = root["submission"]?.objectValue else {
                throw VerifierMappingError.missingRequiredField("submission")
            }
            let reports = root["reports"]?.arrayValue?.compactMap(\.objectValue) ?? []
            let request = VerifierRequest(
                submission: submission,
                reports: reports,
                isAdminApproved: root["isAdminApproved"]?.boolValue ?? false,
                referenceNow: root["referenceNow"]?.stringValue
            )
            let response = evaluate(request)

            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let outputData = try encoder.encode(response)
            FileHandle.standardOutput.write(outputData)
            FileHandle.standardOutput.write(Data("\n".utf8))
        } catch {
            let errorMessage = "{\"error\":\"\(String(describing: error).replacingOccurrences(of: "\"", with: "\\\""))\"}\n"
            FileHandle.standardError.write(Data(errorMessage.utf8))
            Foundation.exit(1)
        }
    }

    /// 受信した投稿と信頼性報告を `ZD8Domain` の 3 ポリシーで評価します。
    ///
    /// 責務: 入力マッピング・信頼性スコア算出・投稿検証・昇格適格性判定を統合し結果 DTO を返します。
    private static func evaluate(_ request: VerifierRequest) -> VerifierResponse {
        let now = parseDate(request.referenceNow.map(JSONValue.string)) ?? Date()
        let formulaDigest = computeFormulaDigest(from: request.submission)
        let signals = makeDomainSignals(from: request.reports)
        let reliabilityScore = PIDReliabilityScoringPolicy().evaluate(
            signals: signals,
            targetFormulaDigest: formulaDigest,
            referenceNow: now
        )

        do {
            let domainSubmission = try makeDomainSubmission(from: request.submission, referenceNow: now)
            return evaluatePolicies(
                submission: domainSubmission,
                reliabilityScore: reliabilityScore,
                formulaDigest: formulaDigest,
                isAdminApproved: request.isAdminApproved
            )
        } catch {
            return VerifierResponse(
                eligible: false,
                submissionValid: false,
                errors: [String(describing: error)],
                reliabilityScore: reliabilityScore,
                promotedDefinition: nil
            )
        }
    }

    /// ドメインエンティティ構築後に投稿検証と昇格適格性判定を実行します。
    ///
    /// 責務: `PIDDefinitionValidationPolicy` と `PIDPromotionEligibilityPolicy` の双方を評価し重複なくエラーを集約します。
    private static func evaluatePolicies(
        submission: CommunityPIDSubmission,
        reliabilityScore: PIDReliabilityScore,
        formulaDigest: String,
        isAdminApproved: Bool
    ) -> VerifierResponse {
        var errors: [String] = []
        var submissionValid = true
        do {
            try PIDDefinitionValidationPolicy().validateCustomSubmission(submission)
        } catch {
            submissionValid = false
            errors.append(String(describing: error))
        }

        do {
            let promoted = try PIDPromotionEligibilityPolicy().evaluatePromotion(
                submission: submission,
                reliabilityScore: reliabilityScore,
                isAdminApproved: isAdminApproved
            )
            let definitionKey = promoted.definitionKey
            let masterRecordName = "pidm-\(sha256Hex(definitionKey))"
            return VerifierResponse(
                eligible: errors.isEmpty,
                submissionValid: submissionValid,
                errors: errors,
                reliabilityScore: reliabilityScore,
                promotedDefinition: errors.isEmpty ? PromotedDefinitionOutput(
                    recordName: masterRecordName,
                    definitionKey: definitionKey,
                    approvedFormulaDigest: formulaDigest
                ) : nil
            )
        } catch {
            let message = String(describing: error)
            if !errors.contains(message) {
                errors.append(message)
            }
            return VerifierResponse(
                eligible: false,
                submissionValid: submissionValid,
                errors: errors,
                reliabilityScore: reliabilityScore,
                promotedDefinition: nil
            )
        }
    }

    /// 入力辞書から `CommunityPIDSubmission` を構築します。
    ///
    /// 責務: 投稿メタデータ・ライセンス証跡・審査状態・内包 PID 定義をドメイン型へ変換します。
    private static func makeDomainSubmission(
        from raw: [String: JSONValue],
        referenceNow: Date
    ) throws -> CommunityPIDSubmission {
        let definition = try makeDomainDefinition(from: raw)
        let recordName = raw["recordName"]?.nonEmptyString
        let rawID = raw["submissionID"]?.nonEmptyString
            ?? recordName?.replacingOccurrences(of: CommunityPIDSubmission.recordNamePrefix, with: "")
        let id = rawID.flatMap(UUID.init(uuidString:)) ?? UUID()
        let reviewStatus = try parseEnum(
            raw["reviewStatus"],
            defaultValue: CommunitySubmissionStatus.pending,
            field: "reviewStatus"
        )
        return CommunityPIDSubmission(
            id: id,
            recordName: recordName,
            submissionDigest: raw["submissionDigest"]?.stringValue ?? "",
            reporterFingerprint: raw["reporterFingerprint"]?.stringValue ?? "",
            definition: definition,
            displayName: raw["displayName"]?.stringValue ?? "",
            notes: raw["notes"]?.stringValue ?? "",
            sampleHexPayload: parseSampleBytes(raw["sampleHexPayload"]),
            licenseAttestationVersion: raw["licenseAttestationVersion"]?.stringValue ?? "",
            licenseAttestedAt: parseDate(raw["licenseAttestedAt"]),
            reviewStatus: reviewStatus,
            promotedRevision: try parseExactInt(raw["promotedRevision"], field: "promotedRevision"),
            approvedFormulaDigest: raw["approvedFormulaDigest"]?.nonEmptyString,
            submittedAt: parseDate(raw["submittedAt"]) ?? referenceNow
        )
    }

    /// 入力辞書から `OBDPIDDefinition` を構築します。
    ///
    /// 責務: Service/PID/CAN ヘッダーの範囲検査と各定義属性の復元を行います。
    private static func makeDomainDefinition(from raw: [String: JSONValue]) throws -> OBDPIDDefinition {
        guard let serviceInt = try parseExactInt(raw["service"], field: "service"),
              let service = UInt8(exactly: serviceInt) else {
            throw VerifierMappingError.invalidFieldValue("service")
        }
        guard let pid = try parseUInt16(raw["pid"], field: "pid") else {
            throw VerifierMappingError.missingRequiredField("pid")
        }
        return OBDPIDDefinition(
            service: service,
            pid: pid,
            header: try parseUInt16(raw["header"], field: "header"),
            responseHeader: try parseUInt16(raw["responseHeader"], field: "responseHeader"),
            vehicleModelCode: raw["vehicleModelCode"]?.nonEmptyString,
            canonicalMetricKey: raw["canonicalMetricKey"]?.nonEmptyString,
            category: try parseOptionalCategory(raw["category"]),
            transmissionType: try parseEnum(
                raw["transmissionType"],
                defaultValue: OBDPIDTransmissionFilter.any,
                field: "transmissionType"
            ),
            modelYearFrom: try parseExactInt(raw["modelYearFrom"], field: "modelYearFrom"),
            modelYearTo: try parseExactInt(raw["modelYearTo"], field: "modelYearTo"),
            vinPrefix: raw["vinPrefix"]?.nonEmptyString,
            nameKey: raw["nameKey"]?.nonEmptyString ?? CustomOBDPIDDefinition.defaultLocalNameKey,
            requiredByteCount: try parseExactInt(raw["requiredByteCount"], field: "requiredByteCount"),
            formula: raw["formula"]?.nonEmptyString,
            unit: raw["unit"]?.stringValue ?? "",
            minimumValue: raw["minimumValue"]?.doubleValue,
            maximumValue: raw["maximumValue"]?.doubleValue,
            priority: try parseExactInt(raw["priority"], field: "priority") ?? 1,
            pollingTier: try parseEnum(raw["pollingTier"], defaultValue: OBDPIDPollingTier.normal, field: "pollingTier"),
            verificationStatus: try parseEnum(
                raw["verificationStatus"],
                defaultValue: OBDPIDVerificationStatus.experimental,
                field: "verificationStatus"
            ),
            isDeprecated: parseBool(raw["isDeprecated"], defaultValue: false),
            masterSource: try parseEnum(
                raw["masterSource"],
                defaultValue: OBDPIDMasterSource.cloudkitPublic,
                field: "masterSource"
            ),
            sourceURI: raw["sourceURI"]?.stringValue ?? "",
            revision: try parseExactInt(raw["revision"], field: "revision") ?? 1,
            summaryKey: raw["summaryKey"]?.nonEmptyString ?? "obd.pid.help.unconfirmed.summary",
            highValueKey: raw["highValueKey"]?.nonEmptyString ?? "obd.pid.help.unconfirmed.high",
            lowValueKey: raw["lowValueKey"]?.nonEmptyString ?? "obd.pid.help.unconfirmed.low",
            correlationKey: raw["correlationKey"]?.nonEmptyString ?? "obd.pid.help.unconfirmed.correlation",
            originKind: try parseEnum(raw["originKind"], defaultValue: OBDPIDOriginKind.localCustom, field: "originKind")
        )
    }

    /// 報告 JSON 配列を `PIDReliabilitySignal` 配列へ変換します。
    ///
    /// 責務: `reportOutcome` / `outcome` や真偽値・数値フラグの表記揺れを吸収し、評価可能な報告シグナルを抽出します。
    private static func makeDomainSignals(from rawReports: [[String: JSONValue]]) -> [PIDReliabilitySignal] {
        rawReports.compactMap { report in
            let outcomeRaw = (report["reportOutcome"] ?? report["outcome"])?.nonEmptyString
            guard let outcomeRaw,
                  let outcome = PIDReliabilityReportOutcome(rawValue: outcomeRaw),
                  let reportedAt = parseDate(report["reportedAt"]) else {
                return nil
            }
            return PIDReliabilitySignal(
                reporterFingerprint: report["reporterFingerprint"]?.stringValue ?? "",
                outcome: outcome,
                hasReferenceMeterVerification: parseBool(
                    report["hasReferenceMeterVerification"],
                    defaultValue: false
                ),
                observedSampleCount: report["observedSampleCount"]?.intValue ?? 0,
                reportedFormulaDigest: report["reportedFormulaDigest"]?.stringValue ?? "",
                reportedAt: reportedAt
            )
        }
    }

    /// `pid_master_admin.py` と同一の正規化数式ダイジェスト（SHA-256）を算出します。
    ///
    /// 責務: `formula` / `maximumValue` / `minimumValue` / `requiredByteCount` / `unit` の正規化 JSON から 64 文字 16 進ハッシュを生成します。
    private static func computeFormulaDigest(from raw: [String: JSONValue]) -> String {
        let formula = (raw["formula"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let unit = (raw["unit"]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let maxText = raw["maximumValue"]?.doubleValue.flatMap { $0.isFinite ? String($0) : nil } ?? "null"
        let minText = raw["minimumValue"]?.doubleValue.flatMap { $0.isFinite ? String($0) : nil } ?? "null"
        let entries: [(String, String)] = [
            ("formula", canonicalJSONFragment(for: .string(formula))),
            ("maximumValue", maxText),
            ("minimumValue", minText),
            ("requiredByteCount", canonicalJSONFragment(for: raw["requiredByteCount"])),
            ("unit", canonicalJSONFragment(for: .string(unit))),
        ]
        let body = entries.map { "\"\($0.0)\":\($0.1)" }.joined(separator: ",")
        return sha256Hex("{\(body)}")
    }

    /// Python の `json.dumps(..., separators=(",", ":"), ensure_ascii=False)` 互換で値を直列化します。
    ///
    /// 責務: 整数・浮動小数点数・文字列・null の正規化表記を返します。
    private static func canonicalJSONFragment(for value: JSONValue?) -> String {
        switch value {
        case .none, .some(.null):
            return "null"
        case let .some(.int(integer)):
            return String(integer)
        case let .some(.double(decimal)):
            return String(decimal)
        case let .some(.bool(flag)):
            return flag ? "true" : "false"
        case let .some(.string(text)):
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            let data = (try? encoder.encode(text)) ?? Data("\"\"".utf8)
            return String(decoding: data, as: UTF8.self)
        case .some(.array), .some(.object):
            return "null"
        }
    }

    /// 文字列の UTF-8 バイト列から小文字 16 進 SHA-256 ダイジェストを生成します。
    ///
    /// 責務: レコード名および数式ダイジェストの決定論的ハッシュ計算を提供します。
    private static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// ISO-8601 文字列（小数秒有無両対応）またはエポック秒/ミリ秒から `Date` を復元します。
    ///
    /// 責務: CloudKit / Python CLI 双方の日時表現を `Date` へ変換します。
    private static func parseDate(_ value: JSONValue?) -> Date? {
        if let text = value?.nonEmptyString {
            let withFractional = ISO8601DateFormatter()
            withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = withFractional.date(from: text) { return date }
            let standard = ISO8601DateFormatter()
            standard.formatOptions = [.withInternetDateTime]
            return standard.date(from: text)
        }
        if let numeric = value?.doubleValue {
            let seconds = numeric > 10_000_000_000 ? numeric / 1000.0 : numeric
            return Date(timeIntervalSince1970: seconds)
        }
        return nil
    }

    /// 代表生応答バイト列を配列または Base64 文字列から復元します。
    ///
    /// 責務: JSON 数値配列と CloudKit `bytesType` Base64 の双方を `[UInt8]` へ変換します。
    private static func parseSampleBytes(_ value: JSONValue?) -> [UInt8] {
        switch value {
        case let .string(base64):
            return Data(base64Encoded: base64).map(Array.init) ?? []
        case let .array(items):
            return items.compactMap { $0.intValue.flatMap { UInt8(exactly: $0) } }
        default:
            return []
        }
    }

    /// 厳密な整数値を読み取ります（真偽値・小数は拒否）。
    ///
    /// 責務: 数値フィールドへの不正型混入を検知します。
    private static func parseExactInt(_ value: JSONValue?, field: String) throws -> Int? {
        guard let value else { return nil }
        if case .null = value { return nil }
        guard let integer = value.intValue else {
            throw VerifierMappingError.invalidFieldValue(field)
        }
        return integer
    }

    /// 16bit 符号なし整数フィールドを読み取ります。
    ///
    /// 責務: `pid` / `header` / `responseHeader` の `0...65535` 範囲を検査します。
    private static func parseUInt16(_ value: JSONValue?, field: String) throws -> UInt16? {
        guard let integer = try parseExactInt(value, field: field) else { return nil }
        guard let exact = UInt16(exactly: integer) else {
            throw VerifierMappingError.invalidFieldValue(field)
        }
        return exact
    }

    /// 任意の 5 系統カテゴリ文字列を `OBDPIDCategory` へ変換します。
    ///
    /// 責務: 未指定時は `nil`、不正なカテゴリ文字列時は型付きエラーを送出します。
    private static func parseOptionalCategory(_ value: JSONValue?) throws -> OBDPIDCategory? {
        guard let raw = value?.nonEmptyString else { return nil }
        guard let category = OBDPIDCategory(rawValue: raw) else {
            throw VerifierMappingError.invalidFieldValue("category")
        }
        return category
    }

    /// 文字列 RawRepresentable 列挙型を復元し、未指定時は既定値を返します。
    ///
    /// 責務: 列挙型フィールドの既知ケース検証と既定値補完を行います。
    private static func parseEnum<T: RawRepresentable>(
        _ value: JSONValue?,
        defaultValue: T,
        field: String
    ) throws -> T where T.RawValue == String {
        guard let raw = value?.nonEmptyString else { return defaultValue }
        guard let resolved = T(rawValue: raw) else {
            throw VerifierMappingError.invalidFieldValue(field)
        }
        return resolved
    }

    /// 真偽値または `0`/`1` 整数で表現されたフラグを読み取ります。
    ///
    /// 責務: CloudKit `int64Type` 真偽表現と JSON `Bool` を統一的に解釈します。
    private static func parseBool(_ value: JSONValue?, defaultValue: Bool) -> Bool {
        switch value {
        case let .bool(flag): flag
        case let .int(integer): integer != 0
        default: defaultValue
        }
    }
}

PIDMasterVerifierCLI.run()
