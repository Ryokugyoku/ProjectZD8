import Foundation

/// 外部またはPublic DB由来のPID定義が安全・整合性契約に違反した理由です。
nonisolated public enum PIDDefinitionValidationError: Error, Equatable, Sendable {
    /// 読取専用許可リスト外のService番号が指定されています。
    case unsupportedService(UInt8)
    /// 送信CANヘッダーが11bit範囲（`0...0x7FF`）外です。
    case invalidHeader(UInt16)
    /// 受信CANヘッダーが11bit範囲（`0...0x7FF`）外です。
    case invalidResponseHeader(UInt16)
    /// 車種型式コードが `^[A-Z0-9-]{2,16}$` に一致しません。
    case invalidVehicleModelCode
    /// `header` と `vehicleModelCode` の片方だけが設定されています。
    case incompleteVehicleSpecificIdentity
    /// Public DB 取り込みでは標準PIDまたは車種未指定の定義を許可しません。
    case standardPIDNotAllowedInPublicMaster
    /// `requiredByteCount` と `formula` の有無やバイト数範囲（`1...8`）が不整合です。
    case invalidFormulaContract
    /// `formula` 設定時に単位が空です。
    case invalidUnit
    /// `OBDPIDFormulaEvaluator.validate` に失敗しました。
    case invalidFormulaSyntax(OBDPIDFormulaError)
    /// 最小値・最大値の組または有限値大小関係が不正です。
    case invalidValueRange
    /// `sourceURI` のスキームまたは形式が許可されていません。
    case invalidSourceURI
    /// ローカライズキーまたは共通指標キーの形式（ASCII `1...128`）が不正です。
    case invalidKeyFormat(String)
    /// `vinPrefix` の形式（ASCII 英数字 `1...17` 文字）が不正です。
    case invalidVINPrefix
    /// `revision` が1未満です。
    case invalidRevision
    /// 対象モデル年式の上下限が逆転しています。
    case invalidModelYearRange
    /// 検証済み定義の単位が共通項目カタログの期待単位契約と一致しません。
    case unitContractMismatch(metricKey: String, expectedUnit: String, actualUnit: String)
}

/// Public DB や外部マスタから取り込むPID定義の安全性・整合性を検証します。
nonisolated public struct PIDDefinitionValidationPolicy: Sendable {
    /// 読取専用の許可済みOBD/UDS Service番号集合です。
    public static let allowedReadOnlyServices: Set<UInt8> = [0x01, 0x21, 0x22]
    /// 許可する `sourceURI` スキーム集合です。
    private static let allowedURISchemes: Set<String> = ["projectzd8", "https"]

    /// 検証ポリシーを生成します。
    ///
    /// 責務: ステートレスなPID定義バリデータを生成します。
    public init() {}

    /// PID定義の基本安全性・数式・値域・メタデータ整合性を検証します。
    ///
    /// 責務: 書込み系サービス遮断、11bit CANヘッダー、数式DoS検証、値域・キー形式を一括検査します。
    /// - Parameter definition: 検証対象のPID定義。
    /// - Throws: 契約違反時は対応する `PIDDefinitionValidationError`。
    public func validate(_ definition: OBDPIDDefinition) throws {
        try validateServiceAndHeaders(definition)
        try validateVehicleScope(definition)
        try validateFormulaAndUnit(definition)
        try validateCanonicalUnitContract(definition)
        try validateValueRange(definition)
        try validateMetadataAndKeys(definition)
    }

    /// CloudKit Public DB 共通マスタとして取り込める車種専用拡張定義かを検証します。
    ///
    /// 責務: 基本検証に加え、車種専用必須条件と3分類ルール（標準Service `0x01` の重複配信禁止）を強制します。
    /// - Parameter definition: Public DB から取得したPID定義候補。
    /// - Throws: Public DB 取り込み規約違反時は `PIDDefinitionValidationError`。
    public func validatePublicMaster(_ definition: OBDPIDDefinition) throws {
        guard definition.service != 0x01,
              definition.header != nil,
              definition.vehicleModelCode != nil else {
            throw PIDDefinitionValidationError.standardPIDNotAllowedInPublicMaster
        }
        try validate(definition)
    }

    /// Service許可リストと11bit CANヘッダー範囲を検証します。
    ///
    /// 責務: 読取専用サービス `{0x01, 0x21, 0x22}` 以外のUDS書込み系サービスや範囲外CAN IDを拒否します。
    private func validateServiceAndHeaders(_ definition: OBDPIDDefinition) throws {
        guard Self.allowedReadOnlyServices.contains(definition.service) else {
            throw PIDDefinitionValidationError.unsupportedService(definition.service)
        }
        if let header = definition.header, header > 0x7FF {
            throw PIDDefinitionValidationError.invalidHeader(header)
        }
        if let responseHeader = definition.responseHeader, responseHeader > 0x7FF {
            throw PIDDefinitionValidationError.invalidResponseHeader(responseHeader)
        }
    }

    /// 車種専用識別条件（型式・ヘッダー・年式範囲）の整合性を検証します。
    ///
    /// 責務: `header` と `vehicleModelCode` の対整合性、型式フォーマット、年式上下限を保証します。
    private func validateVehicleScope(_ definition: OBDPIDDefinition) throws {
        let matchingPolicy = VehicleConnectionMatchingPolicy()
        if let rawModelCode = definition.vehicleModelCode {
            guard matchingPolicy.normalizedModelCode(rawModelCode) != nil else {
                throw PIDDefinitionValidationError.invalidVehicleModelCode
            }
            guard definition.header != nil else {
                throw PIDDefinitionValidationError.incompleteVehicleSpecificIdentity
            }
        } else if definition.header != nil {
            throw PIDDefinitionValidationError.incompleteVehicleSpecificIdentity
        }
        if let from = definition.modelYearFrom, let to = definition.modelYearTo, from > to {
            throw PIDDefinitionValidationError.invalidModelYearRange
        }
    }

    /// 数式・必要バイト数・単位の契約および数式構文を検証します。
    ///
    /// 責務: 数式あり時のバイト数 `1...8`・単位非空・静的DoS/構文チェックを強制します。
    private func validateFormulaAndUnit(_ definition: OBDPIDDefinition) throws {
        switch (definition.requiredByteCount, definition.formula) {
        case (nil, nil):
            try validateUnitString(definition.unit, requireNonEmpty: false)
        case let (byteCount?, formula?):
            guard (1...8).contains(byteCount), !formula.isEmpty else {
                throw PIDDefinitionValidationError.invalidFormulaContract
            }
            try validateUnitString(definition.unit, requireNonEmpty: true)
            do {
                try OBDPIDFormulaEvaluator.validate(formula, requiredByteCount: byteCount)
            } catch let error as OBDPIDFormulaError {
                throw PIDDefinitionValidationError.invalidFormulaSyntax(error)
            }
        default:
            throw PIDDefinitionValidationError.invalidFormulaContract
        }
    }

    /// 単位文字列の空文字可否・長さ上限（32 文字）・制御文字禁止を検証します。
    ///
    /// 責務: 改行・制御文字・過長文字列が単位表示や DB へ流入するのを防ぎます。
    private func validateUnitString(_ unit: String, requireNonEmpty: Bool) throws {
        let trimmed = unit.trimmingCharacters(in: .whitespacesAndNewlines)
        if requireNonEmpty && trimmed.isEmpty {
            throw PIDDefinitionValidationError.invalidUnit
        }
        guard unit.count <= 32,
              !unit.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw PIDDefinitionValidationError.invalidUnit
        }
    }

    /// 検証済みかつデコード可能な共通指標定義の単位契約を検査します。
    ///
    /// 責務: `.verified && isDecodable && canonicalMetricKey != nil` 時のみカタログ期待単位との一致を必須とし、`.experimental` はバイパスします。
    private func validateCanonicalUnitContract(_ definition: OBDPIDDefinition) throws {
        guard definition.verificationStatus == .verified,
              definition.isDecodable,
              let canonicalKey = definition.canonicalMetricKey,
              let descriptor = CanonicalMetricCatalog.descriptor(for: canonicalKey) else {
            return
        }
        guard descriptor.acceptsUnit(definition.unit) else {
            throw PIDDefinitionValidationError.unitContractMismatch(
                metricKey: descriptor.key.rawValue,
                expectedUnit: descriptor.expectedUnit,
                actualUnit: definition.unit
            )
        }
    }

    /// 最小値・最大値の有限性と大小関係を検証します。
    ///
    /// 責務: 範囲の両端欠落整合性と `minimumValue <= maximumValue` を保証します。
    private func validateValueRange(_ definition: OBDPIDDefinition) throws {
        switch (definition.minimumValue, definition.maximumValue) {
        case (nil, nil):
            return
        case let (minVal?, maxVal?):
            guard minVal.isFinite, maxVal.isFinite, minVal <= maxVal else {
                throw PIDDefinitionValidationError.invalidValueRange
            }
        default:
            throw PIDDefinitionValidationError.invalidValueRange
        }
    }

    /// 参照URI、改訂番号、および各種キー文字列の形式を検証します。
    ///
    /// 責務: 許可URIスキーム、`revision >= 1`、および許可ASCIIキー文字集合を強制します。
    private func validateMetadataAndKeys(_ definition: OBDPIDDefinition) throws {
        guard definition.revision >= 1 else {
            throw PIDDefinitionValidationError.invalidRevision
        }
        try validateVINPrefix(definition.vinPrefix)
        try validateSourceURI(definition.sourceURI)
        try validateIdentifierKey(definition.nameKey)
        if let canonicalKey = definition.canonicalMetricKey {
            try validateIdentifierKey(canonicalKey)
        }
        try validateIdentifierKey(definition.summaryKey)
        try validateIdentifierKey(definition.highValueKey)
        try validateIdentifierKey(definition.lowValueKey)
        try validateIdentifierKey(definition.correlationKey)
    }

    /// `vinPrefix` が設定されている場合に ASCII 英数字 `1...17` 文字かつ制御文字なしであるかを検証します。
    ///
    /// 責務: 不正文字や過長な VIN 接頭辞が `definitionKey` および DB 索引へ流入するのを防ぎます。
    private func validateVINPrefix(_ rawPrefix: String?) throws {
        guard let rawPrefix else { return }
        let trimmed = rawPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawPrefix.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw PIDDefinitionValidationError.invalidVINPrefix
        }
        guard !trimmed.isEmpty else { return }
        guard rawPrefix == trimmed,
              (1...17).contains(trimmed.count),
              trimmed.utf8.allSatisfy(Self.isAllowedASCIIAlphanumeric) else {
            throw PIDDefinitionValidationError.invalidVINPrefix
        }
    }

    /// 1 バイト ASCII 文字が英数字（`A-Z`, `a-z`, `0-9`）かを判定します。
    ///
    /// 責務: `vinPrefix` 構成文字の厳密な ASCII 英数字判定を提供します。
    private static func isAllowedASCIIAlphanumeric(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || (byte >= 0x30 && byte <= 0x39)
    }

    /// `sourceURI` が許可スキーム（`projectzd8://` / `https://`）か検証します。
    ///
    /// 責務: 不正スキームや空ホストの参照URIを拒否します。
    private func validateSourceURI(_ rawURI: String) throws {
        let trimmed = rawURI.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == rawURI,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              Self.allowedURISchemes.contains(scheme),
              let host = url.host,
              !host.isEmpty else {
            throw PIDDefinitionValidationError.invalidSourceURI
        }
    }

    /// 識別キー文字列がASCII英数字・`.`・`_`・`-` のみで構成され長さ `1...128` か検証します。
    ///
    /// 責務: 制御文字や不正記号を含むキーの流入を防ぎます。
    private func validateIdentifierKey(_ key: String) throws {
        guard (1...128).contains(key.count),
              key.utf8.allSatisfy(Self.isAllowedIdentifierASCII) else {
            throw PIDDefinitionValidationError.invalidKeyFormat(key)
        }
    }

    /// 1バイトASCII文字がキー許可文字集合に含まれるか判定します。
    ///
    /// 責務: 英数字および `.`, `_`, `-` のみをキー構成文字として許可します。
    private static func isAllowedIdentifierASCII(_ byte: UInt8) -> Bool {
        let isUpper = byte >= 0x41 && byte <= 0x5A
        let isLower = byte >= 0x61 && byte <= 0x7A
        let isDigit = byte >= 0x30 && byte <= 0x39
        let isPunctuation = byte == 0x2E || byte == 0x5F || byte == 0x2D
        return isUpper || isLower || isDigit || isPunctuation
    }
}
