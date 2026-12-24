import Foundation

/// 1件の標準または車種専用OBD PIDを数値へ変換するための永続化可能な定義です。
nonisolated public struct OBDPIDDefinition: Equatable, Sendable {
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
        correlationKey: String = "obd.pid.help.unconfirmed.correlation"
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
        self.sourceURI = sourceURI
        self.revision = revision
        self.summaryKey = summaryKey
        self.highValueKey = highValueKey
        self.lowValueKey = lowValueKey
        self.correlationKey = correlationKey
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
}
