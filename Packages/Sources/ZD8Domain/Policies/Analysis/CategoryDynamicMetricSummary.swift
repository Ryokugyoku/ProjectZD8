import Foundation

/// 5 系統解析画面（#13〜#17）の Tier 2 動的指標カード 1 件分の集計結果を保持します。
nonisolated public struct CategoryDynamicMetricItem: Sendable, Equatable, Identifiable {
    /// 一意識別子です（原則として整形済み OBD 要求コード）。
    public let id: String
    /// OBD Service / PID / ヘッダー要求識別子です。
    public let request: OBDPIDRequest
    /// 対応する共通指標キーです（未設定・未知キー時は `nil`）。
    public let canonicalMetricKey: CanonicalMetricKey?
    /// 分類先の 5 系統カテゴリです。
    public let category: OBDPIDCategory
    /// 表示名またはローカライズキーです。
    public let displayName: String
    /// 数値の単位です。
    public let unit: String
    /// 統計計算に使用した有効サンプル件数です。
    public let sampleCount: Int
    /// 有効サンプルの最小値です。
    public let minValue: Double
    /// 有効サンプルの中央値（p50）です。
    public let medianValue: Double
    /// 有効サンプルの 95 パーセンタイル値です。
    public let p95Value: Double
    /// 有効サンプルの最大値です。
    public let maxValue: Double
    /// 時系列上で最後に観測された有効値です。
    public let latestValue: Double?
    /// 有効間隔（`dt > 0`）の実測中央値（秒）です。算出不能時は `nil` です。
    public let medianGapSeconds: TimeInterval?
    /// 適用された PID 定義の改訂番号です（未解決時は `nil`）。
    public let definitionRevision: Int?
    /// PID 定義の由来（データ元）区分です。
    public let originKind: OBDPIDOriginKind
    /// 透明性インスペクター用の算出根拠記述モデルです。
    public let evidence: CalculationEvidenceDescriptor

    /// Tier 2 動的指標カード項目を生成します。
    ///
    /// 責務: 統計値・ギャップ情報・定義メタデータ・算出根拠を不変値として保持します。
    public init(
        id: String,
        request: OBDPIDRequest,
        canonicalMetricKey: CanonicalMetricKey?,
        category: OBDPIDCategory,
        displayName: String,
        unit: String,
        sampleCount: Int,
        minValue: Double,
        medianValue: Double,
        p95Value: Double,
        maxValue: Double,
        latestValue: Double?,
        medianGapSeconds: TimeInterval?,
        definitionRevision: Int?,
        originKind: OBDPIDOriginKind,
        evidence: CalculationEvidenceDescriptor
    ) {
        self.id = id
        self.request = request
        self.canonicalMetricKey = canonicalMetricKey
        self.category = category
        self.displayName = displayName
        self.unit = unit
        self.sampleCount = sampleCount
        self.minValue = minValue
        self.medianValue = medianValue
        self.p95Value = p95Value
        self.maxValue = maxValue
        self.latestValue = latestValue
        self.medianGapSeconds = medianGapSeconds
        self.definitionRevision = definitionRevision
        self.originKind = originKind
        self.evidence = evidence
    }
}

/// 単一系統の Tier 2 動的指標集約サマリーを保持します。
nonisolated public struct CategoryDynamicMetricSummary: Sendable, Equatable {
    /// 対象の 5 系統カテゴリです。
    public let category: OBDPIDCategory
    /// 当該系統に属する Tier 2 動的指標項目一覧です。
    public let items: [CategoryDynamicMetricItem]
    /// `.experimental` または `.localCustom` のため分類前に除外したサンプル件数です。
    public let excludedExperimentalOrLocalCount: Int
    /// `OBDPIDCategoryResolver.resolveOptional` が `nil` を返したため除外した未分類サンプル件数です。
    public let excludedUnclassifiedCount: Int

    /// 単一系統の Tier 2 動的指標集約サマリーを生成します。
    ///
    /// 責務: 集計済み指標項目一覧および除外境界件数を不変値として保持します。
    public init(
        category: OBDPIDCategory,
        items: [CategoryDynamicMetricItem],
        excludedExperimentalOrLocalCount: Int,
        excludedUnclassifiedCount: Int
    ) {
        self.category = category
        self.items = items
        self.excludedExperimentalOrLocalCount = max(0, excludedExperimentalOrLocalCount)
        self.excludedUnclassifiedCount = max(0, excludedUnclassifiedCount)
    }
}
