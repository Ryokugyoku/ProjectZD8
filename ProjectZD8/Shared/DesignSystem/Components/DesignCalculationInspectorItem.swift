import Foundation

/// 計算根拠インスペクタ（シート・ポップオーバー共通）へ渡す表示用プリミティブデータです。
///
/// 特定の機能ドメイン型へ依存せず、ローカライズキーおよび整形済み文字列のみを保持します。
struct DesignCalculationInspectorItem: Equatable, Sendable, Identifiable {
    /// 参照した PID を表すネスト項目です。
    struct PIDEntry: Equatable, Sendable, Identifiable {
        /// 一意識別子です。
        let id: String
        /// 等幅表示用の PID コード文字列です（例: `"01/5C"`, `"7A3 / 22 10D2"`）。
        let hexCode: String
        /// PID 名称のローカライズキーです。
        let labelKey: String
        /// 適用された定義リビジョン文字列です（例: `"rev.4"`）。
        let revisionText: String?
        /// 採用された定義配信元のローカライズキーです。
        let sourceKey: String?

        /// PID 項目を生成します。
        ///
        /// 責務: 1 件の PID 表示情報（識別子・16進コード・ラベルキー・リビジョン・採用ソース）を保持します。
        init(
            id: String? = nil,
            hexCode: String,
            labelKey: String,
            revisionText: String? = nil,
            sourceKey: String? = nil
        ) {
            self.id = id ?? "\(hexCode)-\(labelKey)"
            self.hexCode = hexCode
            self.labelKey = labelKey
            self.revisionText = revisionText
            self.sourceKey = sourceKey
        }
    }

    /// 参考しきい値を表すネスト項目です。
    struct ThresholdEntry: Equatable, Sendable, Identifiable {
        /// 一意識別子です。
        let id: String
        /// しきい値項目のラベルまたはローカライズキーです。
        let label: String
        /// 整形済みの数値文字列です。
        let valueText: String

        /// 参考しきい値項目を生成します。
        ///
        /// 責務: 1 件のしきい値表示情報（識別子・ラベル・値文字列）を保持します。
        init(id: String? = nil, label: String, valueText: String) {
            self.id = id ?? label
            self.label = label
            self.valueText = valueText
        }
    }

    /// インスペクタ項目の一意識別子です。
    let id: String
    /// 見出しタイトルのローカライズキーです。
    let titleKey: String
    /// 使用した PID 項目一覧です。
    let pidItems: [PIDEntry]
    /// 使用した気象項目のローカライズキー一覧です。
    let weatherMetricKeys: [String]
    /// データ抽出条件の説明一覧です。
    let extractionConditions: [String]
    /// 等幅カードへ表示する算出式文字列です。
    let formulaExpression: String
    /// 参考しきい値一覧です。
    let referenceThresholds: [ThresholdEntry]
    /// サンプル数バッジ文字列です（例: `"n = 1,240"`）。
    let sampleCountText: String
    /// 物理推定上の限界・未考慮事項の一覧です。
    let limitations: [String]

    /// 計算根拠インスペクタ用の表示データを生成します。
    ///
    /// 責務: インスペクタ描画に必要なすべてのプリミティブ文字列および構造化配列を保持します。
    init(
        id: String,
        titleKey: String,
        pidItems: [PIDEntry] = [],
        weatherMetricKeys: [String] = [],
        extractionConditions: [String] = [],
        formulaExpression: String = "",
        referenceThresholds: [ThresholdEntry] = [],
        sampleCountText: String = "",
        limitations: [String] = []
    ) {
        self.id = id
        self.titleKey = titleKey
        self.pidItems = pidItems
        self.weatherMetricKeys = weatherMetricKeys
        self.extractionConditions = extractionConditions
        self.formulaExpression = formulaExpression
        self.referenceThresholds = referenceThresholds
        self.sampleCountText = sampleCountText
        self.limitations = limitations
    }
}
