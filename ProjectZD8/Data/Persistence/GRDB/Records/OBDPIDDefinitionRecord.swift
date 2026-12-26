import Foundation
import GRDB
import ZD8Domain

/// `obd_pid_definitions` テーブルとDomain定義を相互変換するレコードです。
nonisolated struct OBDPIDDefinitionRecord: Codable, FetchableRecord, PersistableRecord {
    /// 永続化先テーブル名です。
    static let databaseTableName = "obd_pid_definitions"

    /// 8列正規化キーから生成される永続主キーです。
    let definitionKey: String
    /// OBD Service番号です。
    let service: Int
    /// Service内PID番号（`0...65535`）です。
    let pid: Int
    /// 送信先の11bit CANヘッダーです。
    let header: Int?
    /// 正規化主キー構成用の送信ヘッダー整数です（未指定時は `-1`）。
    let headerKey: Int
    /// 受信フィルタ用の11bit CANヘッダーです。
    let responseHeader: Int?
    /// 適用対象の車両型式です。
    let vehicleModelCode: String?
    /// 正規化主キー構成用の大文字型式コードです（未指定時は空文字）。
    let modelCodeKey: String
    /// 同義指標統合用の共通キーです。
    let canonicalMetricKey: String?
    /// カタログ未登録または独自PID向けの明示5系統カテゴリです。
    let category: String?
    /// 対象トランスミッション区分です。
    let transmissionType: String
    /// 対象モデル年式の下限です。
    let modelYearFrom: Int?
    /// 正規化主キー構成用の年式下限整数です（未指定時は `-1`）。
    let modelYearFromKey: Int
    /// 対象モデル年式の上限です。
    let modelYearTo: Int?
    /// 正規化主キー構成用の年式上限整数です（未指定時は `-1`）。
    let modelYearToKey: Int
    /// 対象VINの接頭辞です。
    let vinPrefix: String?
    /// 正規化主キー構成用の大文字VIN接頭辞です（未指定時は空文字）。
    let vinPrefixKey: String
    /// 表示名の安定キーです。
    let nameKey: String
    /// 変換に必要な応答バイト数です。
    let requiredByteCount: Int?
    /// 制限付き変換数式です。
    let formula: String?
    /// 計算結果の単位です。
    let unit: String
    /// 許容最小値です。
    let minimumValue: Double?
    /// 許容最大値です。
    let maximumValue: Double?
    /// 同義指標内の優先度です。
    let priority: Int
    /// ポーリング更新頻度階層です。
    let pollingTier: String
    /// 校正・検証状態です。
    let verificationStatus: String
    /// 廃止済みフラグです。
    let isDeprecated: Bool
    /// 配信元区分です。
    let masterSource: String
    /// 定義のデータ元区分です。
    let originKind: String
    /// 定義根拠のURI文字列です。
    let sourceURI: String
    /// 定義の単調増加改訂番号です。
    let revision: Int
    /// 項目概要のローカライズキーです。
    let summaryKey: String
    /// 高値時説明のローカライズキーです。
    let highValueKey: String
    /// 低値時説明のローカライズキーです。
    let lowValueKey: String
    /// 相関項目説明のローカライズキーです。
    let correlationKey: String

    /// Domain定義から永続化レコードを生成します。
    ///
    /// 責務: 1件のPID Domain定義を全正規化列と拡張属性を持つSQLite列型へ損失なく写像します。
    /// - Parameter definition: 永続化するPID定義。
    init(definition: OBDPIDDefinition) {
        definitionKey = definition.definitionKey
        service = Int(definition.service)
        pid = Int(definition.pid)
        header = definition.header.map(Int.init)
        headerKey = definition.header.map(Int.init) ?? -1
        responseHeader = definition.responseHeader.map(Int.init)
        vehicleModelCode = definition.vehicleModelCode
        modelCodeKey = VehicleConnectionMatchingPolicy().normalizedModelCode(definition.vehicleModelCode) ?? ""
        canonicalMetricKey = definition.canonicalMetricKey
        category = definition.category?.rawValue
        transmissionType = definition.transmissionType.rawValue
        modelYearFrom = definition.modelYearFrom
        modelYearFromKey = definition.modelYearFrom ?? -1
        modelYearTo = definition.modelYearTo
        modelYearToKey = definition.modelYearTo ?? -1
        vinPrefix = definition.vinPrefix
        vinPrefixKey = definition.vinPrefix?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        nameKey = definition.nameKey
        requiredByteCount = definition.requiredByteCount
        formula = definition.formula
        unit = definition.unit
        minimumValue = definition.minimumValue
        maximumValue = definition.maximumValue
        priority = definition.priority
        pollingTier = definition.pollingTier.rawValue
        verificationStatus = definition.verificationStatus.rawValue
        isDeprecated = definition.isDeprecated
        masterSource = definition.masterSource.rawValue
        originKind = definition.originKind.rawValue
        sourceURI = definition.sourceURI
        revision = definition.revision
        summaryKey = definition.summaryKey
        highValueKey = definition.highValueKey
        lowValueKey = definition.lowValueKey
        correlationKey = definition.correlationKey
    }

    /// 永続化列値を直接受け取ってレコードを生成します。
    ///
    /// 責務: テストまたはDB直接指定用の列値から正規化キーを補完してレコードを構築します。
    init(
        service: Int,
        pid: Int,
        header: Int? = nil,
        responseHeader: Int? = nil,
        vehicleModelCode: String? = nil,
        canonicalMetricKey: String? = nil,
        category: String? = nil,
        transmissionType: String = OBDPIDTransmissionFilter.any.rawValue,
        modelYearFrom: Int? = nil,
        modelYearTo: Int? = nil,
        vinPrefix: String? = nil,
        nameKey: String,
        requiredByteCount: Int?,
        formula: String?,
        unit: String,
        minimumValue: Double?,
        maximumValue: Double?,
        priority: Int = 1,
        pollingTier: String = OBDPIDPollingTier.normal.rawValue,
        verificationStatus: String = OBDPIDVerificationStatus.verified.rawValue,
        isDeprecated: Bool = false,
        masterSource: String = OBDPIDMasterSource.bundled.rawValue,
        sourceURI: String,
        revision: Int,
        summaryKey: String = "obd.pid.help.unconfirmed.summary",
        highValueKey: String = "obd.pid.help.unconfirmed.high",
        lowValueKey: String = "obd.pid.help.unconfirmed.low",
        correlationKey: String = "obd.pid.help.unconfirmed.correlation",
        originKind: String = OBDPIDOriginKind.officialAdmin.rawValue
    ) {
        let resolvedHeaderKey = header ?? -1
        let resolvedModelCodeKey = VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode) ?? ""
        let resolvedYearFromKey = modelYearFrom ?? -1
        let resolvedYearToKey = modelYearTo ?? -1
        let resolvedVinPrefixKey = vinPrefix?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        definitionKey = "s\(service)-p\(pid)-h\(resolvedHeaderKey)-m\(resolvedModelCodeKey)"
            + "-t\(transmissionType)-yf\(resolvedYearFromKey)-yt\(resolvedYearToKey)-v\(resolvedVinPrefixKey)"
        self.service = service
        self.pid = pid
        self.header = header
        headerKey = resolvedHeaderKey
        self.responseHeader = responseHeader
        self.vehicleModelCode = vehicleModelCode
        modelCodeKey = resolvedModelCodeKey
        self.canonicalMetricKey = canonicalMetricKey
        self.category = category
        self.transmissionType = transmissionType
        self.modelYearFrom = modelYearFrom
        modelYearFromKey = resolvedYearFromKey
        self.modelYearTo = modelYearTo
        modelYearToKey = resolvedYearToKey
        self.vinPrefix = vinPrefix
        vinPrefixKey = resolvedVinPrefixKey
        self.nameKey = nameKey
        self.requiredByteCount = requiredByteCount
        self.formula = formula
        self.unit = unit
        self.minimumValue = minimumValue
        self.maximumValue = maximumValue
        self.priority = priority
        self.pollingTier = pollingTier
        self.verificationStatus = verificationStatus
        self.isDeprecated = isDeprecated
        self.masterSource = masterSource
        self.originKind = originKind
        self.sourceURI = sourceURI
        self.revision = revision
        self.summaryKey = summaryKey
        self.highValueKey = highValueKey
        self.lowValueKey = lowValueKey
        self.correlationKey = correlationKey
    }

    /// レコードをDomain定義へ変換します。
    ///
    /// 責務: 検証済みDB列（16bit `pid`、11bit CANヘッダー、各種列挙値）を1件のDomain定義へ写像します。
    /// - Returns: 全識別子および列挙値が有効範囲内の場合のDomain定義。範囲外の場合は `nil`。
    func makeDomainDefinition() -> OBDPIDDefinition? {
        guard let service = UInt8(exactly: service),
              let pid = UInt16(exactly: pid),
              let decodedHeader = Self.decodeCANHeader(header),
              let decodedResponseHeader = Self.decodeCANHeader(responseHeader),
              let attributes = decodeDomainAttributes() else {
            return nil
        }
        let definition = OBDPIDDefinition(
            service: service,
            pid: pid,
            header: decodedHeader,
            responseHeader: decodedResponseHeader,
            vehicleModelCode: vehicleModelCode,
            canonicalMetricKey: canonicalMetricKey,
            category: category.flatMap(OBDPIDCategory.init(rawValue:)),
            transmissionType: attributes.transmission,
            modelYearFrom: modelYearFrom,
            modelYearTo: modelYearTo,
            vinPrefix: vinPrefix,
            nameKey: nameKey,
            requiredByteCount: requiredByteCount,
            formula: formula,
            unit: unit,
            minimumValue: minimumValue,
            maximumValue: maximumValue,
            priority: priority,
            pollingTier: attributes.pollingTier,
            verificationStatus: attributes.verificationStatus,
            isDeprecated: isDeprecated,
            masterSource: attributes.masterSource,
            sourceURI: sourceURI,
            revision: revision,
            summaryKey: summaryKey,
            highValueKey: highValueKey,
            lowValueKey: lowValueKey,
            correlationKey: correlationKey,
            originKind: attributes.originKind
        )
        return definition.hasValidMasterSourceOriginCombination() ? definition : nil
    }

    /// 保存済み列挙属性文字列をDomain列挙型組へ復号します。
    ///
    /// 責務: トランスミッション・ポーリング階層・検証状態・配信元・データ元の各文字列を型安全に変換します。
    /// - Returns: すべて有効な列挙値である場合のタプル。未知文字列が含まれる場合は `nil`。
    private func decodeDomainAttributes() -> (
        transmission: OBDPIDTransmissionFilter,
        pollingTier: OBDPIDPollingTier,
        verificationStatus: OBDPIDVerificationStatus,
        masterSource: OBDPIDMasterSource,
        originKind: OBDPIDOriginKind
    )? {
        guard let transmission = OBDPIDTransmissionFilter(rawValue: transmissionType),
              let pollingTier = OBDPIDPollingTier(rawValue: pollingTier),
              let verificationStatus = OBDPIDVerificationStatus(rawValue: verificationStatus),
              let masterSource = OBDPIDMasterSource(rawValue: masterSource),
              let originKind = OBDPIDOriginKind(rawValue: originKind) else {
            return nil
        }
        return (transmission, pollingTier, verificationStatus, masterSource, originKind)
    }

    /// 保存済み任意CANヘッダーを11bit範囲（`0...0x7FF`）で復号します。
    ///
    /// 責務: `NULL` は `.some(nil)`、範囲内は `.some(UInt16)`、範囲外は不正を示す `nil` へ変換します。
    /// - Parameter rawHeader: SQLiteに保存されたヘッダー整数。
    /// - Returns: 復号結果。範囲外時は `nil`。
    private static func decodeCANHeader(_ rawHeader: Int?) -> UInt16?? {
        guard let rawHeader else { return .some(nil) }
        guard let value = UInt16(exactly: rawHeader), value <= 0x7FF else { return nil }
        return .some(value)
    }
}
