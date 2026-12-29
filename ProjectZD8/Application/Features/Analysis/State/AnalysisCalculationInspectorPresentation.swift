import Foundation
import ZD8Domain

/// 算出根拠 `ⓘ` インスペクターをドメイン型非依存の汎用 UI 部品へ渡す純粋プレゼンテーションモデルです（C2 準拠）。
nonisolated struct AnalysisCalculationInspectorPresentation: Codable, Equatable, Sendable {
    /// 算出に使用した OBD-II PID 1 件のプリミティブ表示項目です。
    nonisolated struct PIDItem: Codable, Equatable, Identifiable, Sendable {
        /// `Identifiable` 用の一意識別子です。
        let id: String
        /// `01/5C` 形式または `7A3 / 22 10D2` 形式の 16 進コード文字列です。
        let hexCode: String
        /// PID 名称のローカライズキーまたは識別ラベルです。
        let labelKey: String
        /// 適用された PID 定義の改訂番号です（未解決時は `nil`）。
        let definitionRevision: Int?
        /// 適用された PID 定義の配信元ローカライズキーです（未解決時は `nil`）。
        let masterSourceKey: String?
        /// 適用された PID 定義のデータ元由来ローカライズキーです（公式／コミュニティ承認済み。未解決時は `nil`）。
        let originKindKey: String?

        /// 等幅シアンピル表示用のリビジョン文字列（例: `"rev.4"`）です。
        var revisionText: String? {
            definitionRevision.map { "rev.\($0)" }
        }

        /// 既存テスト互換のデフォルト引数付きで PID 表示項目を生成します。
        ///
        /// 責務: 1 件の PID コード・ラベル・定義リビジョン・配信元キー・データ元由来キーを保持します。
        init(
            id: String,
            hexCode: String,
            labelKey: String,
            definitionRevision: Int? = nil,
            masterSourceKey: String? = nil,
            originKindKey: String? = nil
        ) {
            self.id = id
            self.hexCode = hexCode
            self.labelKey = labelKey
            self.definitionRevision = definitionRevision
            self.masterSourceKey = masterSourceKey
            self.originKindKey = originKindKey
        }
    }

    /// 参考しきい値 1 件のプリミティブ表示項目です。
    nonisolated struct ReferenceThresholdItem: Codable, Equatable, Identifiable, Sendable {
        /// `Identifiable` 用の一意識別子です。
        let id: String
        /// しきい値の項目名です。
        let label: String
        /// 単位付きの基準値表記です。
        let valueText: String
    }

    /// インスペクター見出しのローカライズキーまたはタイトルです。
    let titleKey: String
    /// 使用 OBD-II PID のプリミティブ表示項目一覧です。
    let pidItems: [PIDItem]
    /// 使用 WeatherKit 気象項目のローカライズキー一覧です。
    let weatherMetricKeys: [String]
    /// データ抽出条件の説明一覧です。
    let extractionConditions: [String]
    /// 等幅フォント表示用の算出式文字列です。
    let formulaExpression: String
    /// 参考しきい値の表示項目一覧です。
    let referenceThresholds: [ReferenceThresholdItem]
    /// 算出に使用した実測サンプル数（`n`）です。
    let sampleCount: Int
    /// `"n = 123"` 形式の実測サンプル数文字列です。
    let sampleCountText: String
    /// 物理推定上の限界・未考慮事項一覧です。
    let limitations: [String]

    /// 使用 PID 項目が 1 件以上存在するかを示します。
    var hasPIDs: Bool { !pidItems.isEmpty }
    /// 使用気象項目が 1 件以上存在するかを示します。
    var hasWeatherMetrics: Bool { !weatherMetricKeys.isEmpty }
    /// 抽出条件が 1 件以上存在するかを示します。
    var hasExtractionConditions: Bool { !extractionConditions.isEmpty }
    /// 参考しきい値が 1 件以上存在するかを示します。
    var hasReferenceThresholds: Bool { !referenceThresholds.isEmpty }
    /// 限界・未考慮事項が 1 件以上存在するかを示します。
    var hasLimitations: Bool { !limitations.isEmpty }

    /// `CalculationEvidenceDescriptor` から汎用 UI 部品向けのプリミティブ項目群を構築します。
    ///
    /// 責務: `ZD8Domain` 固有型を露出しない純粋表示値へ写像し、適用定義リビジョン・採用ソース・データ元由来も補完します。
    /// C-6 準拠として `definitions[ref.request]?.originKind` 参照のみで由来表示を行い、`.experimental` / `.localCustom` は通常統計へ混入させません。
    /// - Parameters:
    ///   - descriptor: ドメイン層で生成された算出根拠記述子。
    ///   - definitions: 定義メタデータ補完に用いる解決済み定義マップ（任意）。
    /// - Returns: 汎用 UI コンポーネントへ直接渡せるプリミティブ表現。
    static func build(
        from descriptor: CalculationEvidenceDescriptor,
        definitions: [OBDPIDRequest: OBDPIDDefinition] = [:]
    ) -> AnalysisCalculationInspectorPresentation {
        let pids = descriptor.usedPIDs.enumerated().compactMap { index, ref -> PIDItem? in
            let definition = definitions[ref.request]
            if let definition,
               definition.verificationStatus == .experimental || definition.originKind == .localCustom {
                return nil
            }
            let revision = ref.definitionRevision ?? definition?.revision
            let source = ref.masterSource ?? definition?.masterSource
            let originKindKey = definition.flatMap { originLocalizationKey(for: $0.originKind) }
            return PIDItem(
                id: "\(index):\(ref.hexCode)",
                hexCode: ref.hexCode,
                labelKey: ref.label,
                definitionRevision: revision,
                masterSourceKey: source.map(sourceLocalizationKey),
                originKindKey: originKindKey
            )
        }
        let weatherKeys = descriptor.usedWeatherMetrics.map(\.localizationKey)
        let thresholds = descriptor.referenceThresholds.enumerated().map { index, item in
            ReferenceThresholdItem(
                id: "\(index):\(item.label)",
                label: item.label,
                valueText: item.valueText
            )
        }
        let safeSampleCount = max(0, descriptor.sampleCount)
        return AnalysisCalculationInspectorPresentation(
            titleKey: descriptor.title,
            pidItems: pids,
            weatherMetricKeys: weatherKeys,
            extractionConditions: descriptor.extractionConditions,
            formulaExpression: descriptor.formulaExpression,
            referenceThresholds: thresholds,
            sampleCount: safeSampleCount,
            sampleCountText: "n = \(safeSampleCount)",
            limitations: descriptor.limitations
        )
    }

    /// 配信元区分に対応するローカライズキーを返します。
    ///
    /// 責務: `OBDPIDMasterSource` をインスペクター表示用の安定した文言キーへ変換します。
    private static func sourceLocalizationKey(for source: OBDPIDMasterSource) -> String {
        switch source {
        case .bundled: "analysis.inspector.source.bundled"
        case .cloudkitPublic: "analysis.inspector.source.cloudkit_public"
        }
    }

    /// データ元由来区分に対応するローカライズキーを返します。
    ///
    /// 責務: `OBDPIDOriginKind`（管理者公式／コミュニティ承認済み）をインスペクター表示用の安定した文言キーへ変換します。
    private static func originLocalizationKey(for originKind: OBDPIDOriginKind) -> String? {
        switch originKind {
        case .officialAdmin: "analysis.inspector.origin.official_admin"
        case .communityApproved: "analysis.inspector.origin.community_approved"
        case .localCustom: nil
        }
    }

    /// 安全表現検証（`SessionAnalysisSafetyValidator`）対象となる全テキストを収集します。
    ///
    /// 責務: 抽出条件・しきい値説明・限界事項に禁止表現が含まれないかテスト検証できるようにします。
    func collectValidationTexts() -> [String] {
        var texts: [String] = []
        texts.append(contentsOf: extractionConditions)
        texts.append(contentsOf: referenceThresholds.flatMap { [$0.label, $0.valueText] })
        texts.append(contentsOf: limitations)
        return texts
    }
}
