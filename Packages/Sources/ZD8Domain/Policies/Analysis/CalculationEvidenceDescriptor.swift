import Foundation

/// 全解析カードの `ⓘ` 算出根拠インスペクターへ渡す透明性記述モデルです。
nonisolated public struct CalculationEvidenceDescriptor: Equatable, Sendable {
    /// 算出根拠で参照した OBD-II PID 項目です。
    nonisolated public struct PIDReference: Equatable, Sendable {
        /// OBD-II Service / PID 要求識別子です。
        public let request: OBDPIDRequest
        /// PID 名称のローカライズキーまたは識別ラベルです。
        public let label: String
        /// 適用された PID 定義の改訂番号です（未解決時は `nil`）。
        public let definitionRevision: Int?
        /// 適用された PID 定義の配信元区分です（未解決時は `nil`）。
        public let masterSource: OBDPIDMasterSource?

        /// OBD-II PID 参照を生成します。
        ///
        /// 責務: 算出根拠に提示する 1 件の PID 識別子・ラベル・適用定義メタデータを保持します。
        /// - Parameters:
        ///   - request: OBD-II Service / PID 要求。
        ///   - label: 表示名称またはローカライズキー。
        ///   - definitionRevision: 適用定義リビジョン（任意）。
        ///   - masterSource: 適用定義の配信元区分（任意）。
        public init(
            request: OBDPIDRequest,
            label: String,
            definitionRevision: Int? = nil,
            masterSource: OBDPIDMasterSource? = nil
        ) {
            self.request = request
            self.label = label
            self.definitionRevision = definitionRevision
            self.masterSource = masterSource
        }

        /// 適用定義のリビジョンと採用ソースを補完したコピーを返します。
        ///
        /// 責務: ドメインポリシー側で生成された `PIDReference` へワークスペース解決済みの定義メタデータを付与します。
        public func withDefinitionMetadata(
            revision: Int?,
            masterSource: OBDPIDMasterSource?
        ) -> PIDReference {
            PIDReference(
                request: request,
                label: label,
                definitionRevision: revision ?? definitionRevision,
                masterSource: masterSource ?? self.masterSource
            )
        }

        /// 標準 PID は `01/5C` 形式、拡張 PID / CAN ヘッダー付きは `7A3 / 22 10D2` 形式の 16 進表記コードを返します。
        public var hexCode: String {
            if request.service == 0x22 || request.pid > 0xFF || request.header != nil {
                return request.formattedCode
            }
            return String(format: "%02X/%02X", request.service, request.pid)
        }
    }

    /// 算出根拠で参考値として用いたしきい値項目です。
    nonisolated public struct ReferenceThreshold: Equatable, Sendable {
        /// しきい値の名称またはローカライズキーです。
        public let label: String
        /// 単位付きの参考しきい値表記です。
        public let valueText: String

        /// 参考しきい値項目を生成します。
        ///
        /// 責務: 比較・分類に用いた基準値の名称と数値を組で保持します。
        /// - Parameters:
        ///   - label: しきい値名称またはローカライズキー。
        ///   - valueText: 数値と単位を表す文字列。
        public init(label: String, valueText: String) {
            self.label = label
            self.valueText = valueText
        }
    }

    /// インスペクターのタイトルまたはローカライズキーです。
    public let title: String
    /// 計算に使用した OBD-II PID 一覧です。
    public let usedPIDs: [PIDReference]
    /// 計算・補正・フィルタに使用した WeatherKit 気象項目一覧です。
    public let usedWeatherMetrics: [AnalysisWeatherMetricKind]
    /// データ抽出条件の説明一覧です。
    public let extractionConditions: [String]
    /// 等幅フォントで表示する算出式です。
    public let formulaExpression: String
    /// 判定や集計の目安として参照したしきい値一覧です。
    public let referenceThresholds: [ReferenceThreshold]
    /// 算出に使用した実測サンプル数（`n`）です。
    public let sampleCount: Int
    /// 物理推定上の限界・未考慮事項の一覧です。
    public let limitations: [String]

    /// 算出根拠記述モデルを生成します。
    ///
    /// 責務: 使用データ・抽出条件・算出式・参考しきい値・実測サンプル数・限界事項を漏れなく構造化します。
    /// - Parameters:
    ///   - title: タイトルまたはローカライズキー。
    ///   - usedPIDs: 使用 OBD-II PID 一覧。
    ///   - usedWeatherMetrics: 使用気象項目一覧。
    ///   - extractionConditions: 抽出条件一覧。
    ///   - formulaExpression: 等幅算出式。
    ///   - referenceThresholds: 参考しきい値一覧。
    ///   - sampleCount: 実測サンプル数。
    ///   - limitations: 限界・未考慮事項一覧。
    public init(
        title: String,
        usedPIDs: [PIDReference] = [],
        usedWeatherMetrics: [AnalysisWeatherMetricKind] = [],
        extractionConditions: [String] = [],
        formulaExpression: String,
        referenceThresholds: [ReferenceThreshold] = [],
        sampleCount: Int,
        limitations: [String] = []
    ) {
        self.title = title
        self.usedPIDs = usedPIDs
        self.usedWeatherMetrics = usedWeatherMetrics
        self.extractionConditions = extractionConditions
        self.formulaExpression = formulaExpression
        self.referenceThresholds = referenceThresholds
        self.sampleCount = max(0, sampleCount)
        self.limitations = limitations
    }

    /// 保持する `usedPIDs` を変換した新しい記述モデルを返します。
    ///
    /// 責務: 他の抽出条件・算出式・限界事項をそのまま保持しつつ、PID 参照メタデータだけを一括更新します。
    public func updatingPIDReferences(
        _ transform: (PIDReference) -> PIDReference
    ) -> CalculationEvidenceDescriptor {
        CalculationEvidenceDescriptor(
            title: title,
            usedPIDs: usedPIDs.map(transform),
            usedWeatherMetrics: usedWeatherMetrics,
            extractionConditions: extractionConditions,
            formulaExpression: formulaExpression,
            referenceThresholds: referenceThresholds,
            sampleCount: sampleCount,
            limitations: limitations
        )
    }
}
