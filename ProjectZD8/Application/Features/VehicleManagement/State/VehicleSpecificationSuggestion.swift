import Foundation
import ZD8Domain

/// OCR・オンデバイス LLM・オフライン辞書等から得られた車両諸元の入力候補です。
nonisolated struct VehicleSpecificationSuggestion: Equatable, Sendable {
    /// 提案元となった情報源の種別です。
    enum SourceKind: String, Equatable, Sendable {
        /// アプリ内蔵のオフライン車種辞書による照合結果です。
        case offlineCatalog
        /// 17桁 VIN の WMI・年式コードによるオフライン判定結果です。
        case vinDecoded
        /// 書類 OCR テキストをオンデバイス LLM で構造化抽出した結果です。
        case documentOCRLLM
        /// 書類 OCR テキストを決定論的ルールで抽出した結果です。
        case documentOCRRules
        /// 外部 Web ページテキストをオンデバイス LLM で構造化抽出した結果です。
        case webTextLLM
        /// 外部 Web ページテキストを決定論的ルールで抽出した結果です。
        case webTextRules
        /// 米国 NHTSA vPIC API による VIN 照会結果です。
        case nhtsaVPIC
        /// Wikidata 車両知識検索による候補です。
        case wikidata
        /// Wikipedia 車両知識検索による候補です。
        case wikipedia
    }

    /// 提案内容の確からしさを表す信頼度区分です。
    enum Confidence: String, Equatable, Sendable, Comparable {
        /// 部分的または参考程度の推定結果です。
        case low
        /// 複数手がかりから妥当と判断できる推定結果です。
        case medium
        /// 構造化カタログ一致等の高い確度を持つ結果です。
        case high

        /// 信頼度の比較用順位値を返します。
        private var rank: Int {
            switch self {
            case .low: return 0
            case .medium: return 1
            case .high: return 2
            }
        }

        /// 信頼度の大小を比較します。
        ///
        /// 責務: 低い信頼度から高い信頼度への順序関係を提供します。
        static func < (lhs: Confidence, rhs: Confidence) -> Bool {
            lhs.rank < rhs.rank
        }
    }

    /// メーカー名候補です。
    let manufacturer: String?
    /// 車種名候補です。
    let name: String?
    /// 型式コード候補です。
    let modelCode: String?
    /// エンジン型式候補です。
    let engineModel: String?
    /// 動力区分候補です。
    let powertrain: VehiclePowertrainKind?
    /// エネルギー源候補です。
    let energySources: [VehicleEnergySource]
    /// 燃料タンク容量候補（リットル）です。
    let tankCapacityLiters: Double?
    /// モデル年式候補（西暦）です。
    let modelYear: Int?
    /// 提案の生成元種別です。
    let sourceKind: SourceKind
    /// 参照元が Web ページである場合の検証済み URL です。
    let sourceURL: URL?
    /// 提案の信頼度区分です。
    let confidence: Confidence
    /// ユーザー確認を必須とするかを示します。
    let requiresConfirmation: Bool
    /// オンデバイス生成モデルによる抽出結果かを示します。
    let isAIGenerated: Bool

    /// いずれかの主要諸元フィールドが埋まっているかを返します。
    var hasAnySpecificationValue: Bool {
        manufacturer != nil
            || name != nil
            || modelCode != nil
            || engineModel != nil
            || powertrain != nil
            || !energySources.isEmpty
            || tankCapacityLiters != nil
            || modelYear != nil
    }

    /// 車両諸元の入力候補を生成します。
    ///
    /// 責務: 各種抽出・辞書検索の結果をユーザー確認前提の統一 DTO として初期化します。
    init(
        manufacturer: String? = nil,
        name: String? = nil,
        modelCode: String? = nil,
        engineModel: String? = nil,
        powertrain: VehiclePowertrainKind? = nil,
        energySources: [VehicleEnergySource] = [],
        tankCapacityLiters: Double? = nil,
        modelYear: Int? = nil,
        sourceKind: SourceKind,
        sourceURL: URL? = nil,
        confidence: Confidence,
        requiresConfirmation: Bool = true,
        isAIGenerated: Bool = false
    ) {
        self.manufacturer = manufacturer
        self.name = name
        self.modelCode = modelCode
        self.engineModel = engineModel
        self.powertrain = powertrain
        self.energySources = energySources
        self.tankCapacityLiters = tankCapacityLiters
        self.modelYear = modelYear
        self.sourceKind = sourceKind
        self.sourceURL = sourceURL
        self.confidence = confidence
        self.requiresConfirmation = requiresConfirmation
        self.isAIGenerated = isAIGenerated
    }

    /// 検証済み出典 URL と確認必須フラグを強制設定したコピーを返します。
    ///
    /// 責務: 抽出結果や外部候補に対してアプリ側の検証済み URL を強制復元し、ユーザー確認必須を保証します。
    /// - Parameter enforcedURL: アプリ側で検証した安全な HTTPS URL（不要時は `nil`）。
    /// - Returns: `sourceURL` と `requiresConfirmation = true` を強制した候補。
    func withEnforcedSourceURL(_ enforcedURL: URL?) -> VehicleSpecificationSuggestion {
        VehicleSpecificationSuggestion(
            manufacturer: manufacturer,
            name: name,
            modelCode: modelCode,
            engineModel: engineModel,
            powertrain: powertrain,
            energySources: energySources,
            tankCapacityLiters: tankCapacityLiters,
            modelYear: modelYear,
            sourceKind: sourceKind,
            sourceURL: enforcedURL,
            confidence: confidence,
            requiresConfirmation: true,
            isAIGenerated: isAIGenerated
        )
    }
}
