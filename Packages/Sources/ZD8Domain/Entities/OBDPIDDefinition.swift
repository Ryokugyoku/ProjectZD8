import Foundation

/// 1件の標準または車種専用OBD PIDを数値へ変換するための永続化可能な定義です。
nonisolated public struct OBDPIDDefinition: Equatable, Codable, Sendable {
    /// OBD要求のService番号です。
    public let service: UInt8
    /// Service内のPID（標準1バイトまたはUDS 2バイトDID）番号です。
    public let pid: UInt16
    /// 送信先ECUを固定する11bit CANヘッダーです。標準機能アドレスの場合は `nil` です。
    public let header: UInt16?
    /// 応答を受信する11bit CANヘッダー（`ATCRA` 用）です。未指定時は `nil` です。
    public let responseHeader: UInt16?
    /// この定義を使用できる車両型式です。標準PIDの場合は `nil` です。
    public let vehicleModelCode: String?
    /// 同義指標を標準PID優先でフォールバック統合するための共通指標キーです。
    public let canonicalMetricKey: String?
    /// カタログ未登録または独自PID向けの明示5系統カテゴリです。未指定時は `nil` です。
    public let category: OBDPIDCategory?
    /// 対象トランスミッション区分です。
    public let transmissionType: OBDPIDTransmissionFilter
    /// 対象モデル年式の下限（両端含む）です。
    public let modelYearFrom: Int?
    /// 対象モデル年式の上限（両端含む）です。
    public let modelYearTo: Int?
    /// 対象VINの接頭辞条件です。
    public let vinPrefix: String?
    /// 表示名へ解決できる安定キーです。
    public let nameKey: String
    /// 数式が参照する応答データの必要バイト数です。
    public let requiredByteCount: Int?
    /// `A`から`H`までのバイト変数と許可関数を使用する制限付き数式です。
    public let formula: String?
    /// 計算結果の単位です。
    public let unit: String
    /// 規格上または定義上の最小値です。
    public let minimumValue: Double?
    /// 規格上または定義上の最大値です。
    public let maximumValue: Double?
    /// 同一 `canonicalMetricKey` 内の優先度です（大きいほど優先）。
    public let priority: Int
    /// 応答駆動ポーリングの更新頻度階層です。
    public let pollingTier: OBDPIDPollingTier
    /// 定義の校正・検証状態です。
    public let verificationStatus: OBDPIDVerificationStatus
    /// 廃止済み定義かどうかです。
    public let isDeprecated: Bool
    /// 定義の配信元区分です。
    public let masterSource: OBDPIDMasterSource
    /// 定義のデータ元（公式管理者・コミュニティ承認・端末独自）区分です。
    public let originKind: OBDPIDOriginKind
    /// 定義を確認した一次資料のURI文字列です。
    public let sourceURI: String
    /// 同じ識別定義を更新するときの単調増加改訂番号です。
    public let revision: Int
    /// 項目概要を表示するローカライズキーです。
    public let summaryKey: String
    /// 高値時の確認観点を表示するローカライズキーです。
    public let highValueKey: String
    /// 低値時の確認観点を表示するローカライズキーです。
    public let lowValueKey: String
    /// 関連項目を表示するローカライズキーです。
    public let correlationKey: String

    /// 数式を含むPID定義を生成します。
    ///
    /// 責務: 1件のPID識別子と変換契約・適用条件を不変値として固定します。
    /// - Parameters:
    ///   - service: OBD要求のService番号。
    ///   - pid: Service内のPID番号（`0...65535`）。
    ///   - header: 送信先ECUを固定する11bit CANヘッダー。
    ///   - responseHeader: 受信フィルタに用いる11bit CANヘッダー。
    ///   - vehicleModelCode: この定義を使用できる車両型式。
    ///   - canonicalMetricKey: 同義指標統合用の共通キー。
    ///   - category: 5系統カテゴリの明示指定（未指定時は `nil`）。
    ///   - transmissionType: 対象トランスミッション区分。
    ///   - modelYearFrom: 適用開始年式。
    ///   - modelYearTo: 適用終了年式。
    ///   - vinPrefix: 適用VIN接頭辞。
    ///   - nameKey: 表示名の安定キー。
    ///   - requiredByteCount: 数式評価に必要なバイト数。
    ///   - formula: 制限付き数式。
    ///   - unit: 計算結果の単位。
    ///   - minimumValue: 許容最小値。
    ///   - maximumValue: 許容最大値。
    ///   - priority: 同義指標内の優先度。
    ///   - pollingTier: ポーリング頻度階層。
    ///   - verificationStatus: 校正・検証状態。
    ///   - isDeprecated: 廃止済みフラグ。
    ///   - masterSource: 配信元区分。
    ///   - sourceURI: 一次資料のURI文字列。
    ///   - revision: 定義の改訂番号。
    ///   - summaryKey: 項目概要のローカライズキー。
    ///   - highValueKey: 高値時説明のローカライズキー。
    ///   - lowValueKey: 低値時説明のローカライズキー。
    ///   - correlationKey: 相関項目説明のローカライズキー。
    ///   - originKind: 定義のデータ元区分（既定は `.officialAdmin`）。
    public init(
        service: UInt8,
        pid: UInt16,
        header: UInt16? = nil,
        responseHeader: UInt16? = nil,
        vehicleModelCode: String? = nil,
        canonicalMetricKey: String? = nil,
        category: OBDPIDCategory? = nil,
        transmissionType: OBDPIDTransmissionFilter = .any,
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
        pollingTier: OBDPIDPollingTier = .normal,
        verificationStatus: OBDPIDVerificationStatus = .verified,
        isDeprecated: Bool = false,
        masterSource: OBDPIDMasterSource = .bundled,
        sourceURI: String,
        revision: Int,
        summaryKey: String = "obd.pid.help.unconfirmed.summary",
        highValueKey: String = "obd.pid.help.unconfirmed.high",
        lowValueKey: String = "obd.pid.help.unconfirmed.low",
        correlationKey: String = "obd.pid.help.unconfirmed.correlation",
        originKind: OBDPIDOriginKind = .officialAdmin
    ) {
        self.service = service
        self.pid = pid
        self.header = header
        self.responseHeader = responseHeader
        self.vehicleModelCode = vehicleModelCode
        self.canonicalMetricKey = canonicalMetricKey
        self.category = category
        self.transmissionType = transmissionType
        self.modelYearFrom = modelYearFrom
        self.modelYearTo = modelYearTo
        self.vinPrefix = vinPrefix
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

    /// JSON等のエンコード/デコードで使用する符号化キーです。
    private enum CodingKeys: String, CodingKey {
        case service, pid, header, responseHeader, vehicleModelCode, canonicalMetricKey, category
        case transmissionType, modelYearFrom, modelYearTo, vinPrefix, nameKey
        case requiredByteCount, formula, unit, minimumValue, maximumValue, priority
        case pollingTier, verificationStatus, isDeprecated, masterSource, originKind
        case sourceURI, revision, summaryKey, highValueKey, lowValueKey, correlationKey
    }

    /// `originKind` 未含有の旧形式データも `.officialAdmin` として後方互換デコードします。
    ///
    /// 責務: 永続化済みJSONからPID定義を復元し、`originKind` 欠損時は `.officialAdmin` を補完します。
    /// - Parameter decoder: デコード元のデコーダ。
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        service = try container.decode(UInt8.self, forKey: .service)
        pid = try container.decode(UInt16.self, forKey: .pid)
        header = try container.decodeIfPresent(UInt16.self, forKey: .header)
        responseHeader = try container.decodeIfPresent(UInt16.self, forKey: .responseHeader)
        vehicleModelCode = try container.decodeIfPresent(String.self, forKey: .vehicleModelCode)
        canonicalMetricKey = try container.decodeIfPresent(String.self, forKey: .canonicalMetricKey)
        category = try container.decodeIfPresent(OBDPIDCategory.self, forKey: .category)
        transmissionType = try container.decode(OBDPIDTransmissionFilter.self, forKey: .transmissionType)
        modelYearFrom = try container.decodeIfPresent(Int.self, forKey: .modelYearFrom)
        modelYearTo = try container.decodeIfPresent(Int.self, forKey: .modelYearTo)
        vinPrefix = try container.decodeIfPresent(String.self, forKey: .vinPrefix)
        nameKey = try container.decode(String.self, forKey: .nameKey)
        requiredByteCount = try container.decodeIfPresent(Int.self, forKey: .requiredByteCount)
        formula = try container.decodeIfPresent(String.self, forKey: .formula)
        unit = try container.decode(String.self, forKey: .unit)
        minimumValue = try container.decodeIfPresent(Double.self, forKey: .minimumValue)
        maximumValue = try container.decodeIfPresent(Double.self, forKey: .maximumValue)
        priority = try container.decode(Int.self, forKey: .priority)
        pollingTier = try container.decode(OBDPIDPollingTier.self, forKey: .pollingTier)
        verificationStatus = try container.decode(OBDPIDVerificationStatus.self, forKey: .verificationStatus)
        isDeprecated = try container.decode(Bool.self, forKey: .isDeprecated)
        masterSource = try container.decode(OBDPIDMasterSource.self, forKey: .masterSource)
        originKind = try container.decodeIfPresent(OBDPIDOriginKind.self, forKey: .originKind) ?? .officialAdmin
        sourceURI = try container.decode(String.self, forKey: .sourceURI)
        revision = try container.decode(Int.self, forKey: .revision)
        summaryKey = try container.decode(String.self, forKey: .summaryKey)
        highValueKey = try container.decode(String.self, forKey: .highValueKey)
        lowValueKey = try container.decode(String.self, forKey: .lowValueKey)
        correlationKey = try container.decode(String.self, forKey: .correlationKey)
    }

    /// 送信ヘッダーを含むOBD要求識別子です。
    public var request: OBDPIDRequest {
        OBDPIDRequest(service: service, pid: pid, header: header)
    }

    /// 8列正規化キーから決定的に導出する永続一意識別子です。
    public var definitionKey: String {
        let headerKey = header.map(Int.init) ?? -1
        let modelCodeKey = VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode) ?? ""
        let transmissionKey = transmissionType.rawValue
        let yearFromKey = modelYearFrom ?? -1
        let yearToKey = modelYearTo ?? -1
        let vinPrefixKey = vinPrefix?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        return "s\(service)-p\(pid)-h\(headerKey)-m\(modelCodeKey)-t\(transmissionKey)-yf\(yearFromKey)-yt\(yearToKey)-v\(vinPrefixKey)"
    }

    /// 定義式で安全に数値化できるPIDかどうかです。
    public var isDecodable: Bool { requiredByteCount != nil && formula?.isEmpty == false }

    /// 特定車両だけへ要求できる拡張PIDかどうかです。
    public var isVehicleSpecific: Bool {
        header != nil && VehicleConnectionMatchingPolicy().normalizedModelCode(vehicleModelCode) != nil
    }

    /// 同一車両・同一 `definitionKey` の重複表示における由来・検証状態優先度です（大きいほど優先）。
    public var originDisplayPriority: Int {
        switch (verificationStatus, originKind) {
        case (.verified, .officialAdmin): 40
        case (.verified, .communityApproved): 30
        case (.experimental, .officialAdmin), (.experimental, .communityApproved): 20
        case (.experimental, .localCustom): 10
        case (.verified, .localCustom): 0
        }
    }

    /// 公式マスタ格納時の配信経路（`masterSource`）とデータ元（`originKind`）の組合せ整合性を判定します。
    ///
    /// 責務: 同梱マスタへのコミュニティ/ローカル混入や、CloudKit公開マスタへのローカル独自混入を検出します。
    /// - Returns: 許可された公式マスタ格納組合せであれば `true`。
    public func hasValidMasterSourceOriginCombination() -> Bool {
        switch masterSource {
        case .bundled:
            originKind == .officialAdmin
        case .cloudkitPublic:
            originKind == .officialAdmin || originKind == .communityApproved
        }
    }
}
