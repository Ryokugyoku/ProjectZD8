import Foundation

/// オンデバイス生成モデルによる車両諸元抽出の SDK 非依存中間 DTO です。
nonisolated struct VehicleSpecificationExtractionOutput: Equatable, Sendable {
    /// 抽出されたメーカー名です。
    let manufacturer: String?
    /// 抽出された車種名です。
    let name: String?
    /// 抽出された車両型式コードです。
    let modelCode: String?
    /// 抽出されたエンジン型式です。
    let engineModel: String?
    /// 抽出された動力区分の生文字列です。
    let powertrainRawValue: String?
    /// 抽出されたエネルギー源の生文字列配列です。
    let energySourceRawValues: [String]
    /// 抽出された燃料タンク容量（リットル）です。
    let tankCapacityLiters: Double?
    /// 抽出されたモデル年式（西暦）です。
    let modelYear: Int?

    /// 中間出力 DTO を生成します。
    ///
    /// 責務: `FoundationModels` 非依存のテスト・フォールバック境界で利用できる諸元候補データをまとめます。
    init(
        manufacturer: String? = nil,
        name: String? = nil,
        modelCode: String? = nil,
        engineModel: String? = nil,
        powertrainRawValue: String? = nil,
        energySourceRawValues: [String] = [],
        tankCapacityLiters: Double? = nil,
        modelYear: Int? = nil
    ) {
        self.manufacturer = manufacturer
        self.name = name
        self.modelCode = modelCode
        self.engineModel = engineModel
        self.powertrainRawValue = powertrainRawValue
        self.energySourceRawValues = energySourceRawValues
        self.tankCapacityLiters = tankCapacityLiters
        self.modelYear = modelYear
    }
}

/// オンデバイス生成モデルの利用可否を表す SDK 非依存の状態です。
nonisolated enum FoundationModelsVehicleSpecClientAvailability: Equatable, Sendable {
    /// オンデバイスモデルを利用できます。
    case available
    /// Apple Intelligence が無効化されています。
    case appleIntelligenceNotEnabled
    /// 端末が Apple Intelligence 非対応です。
    case deviceNotEligible
    /// モデル資産の準備が完了していません。
    case modelNotReady
    /// その他の理由で利用できません。
    case unavailable
}

/// オンデバイス生成モデル呼び出し時の SDK 非依存エラーです。
nonisolated enum FoundationModelsVehicleSpecClientError: Error, Equatable, Sendable {
    /// モデル資産が利用できません。
    case assetsUnavailable
    /// 構造化生成に失敗または拒否されました。
    case generationFailed
}

/// 車両諸元抽出用のオンデバイス LLM 呼び出しを隔離するクライアント契約です。
nonisolated protocol FoundationModelsVehicleSpecClient: Sendable {
    /// 現在のモデル利用可否状態を返します。
    var availability: FoundationModelsVehicleSpecClientAvailability { get }

    /// 指定したロケールをオンデバイスモデルがサポートしているかを確認します。
    ///
    /// 責務: 入力テキストの言語・地域に対応する生成可否を判定します。
    /// - Parameter locale: 確認対象のロケール。
    /// - Returns: サポート対象であれば `true`。
    func supportsLocale(_ locale: Locale) -> Bool

    /// 指示文とプロンプトから車両諸元の構造化中間 DTO を抽出します。
    ///
    /// 責務: 1 回の要求ごとに独立したセッションで応答を生成し、構造化中間データを返します。
    /// - Parameters:
    ///   - instructions: プロンプトインジェクション防御を含むシステム指示文。
    ///   - prompt: 境界デリミタで分離された非 PII 入力データ。
    /// - Returns: 構造化された抽出中間 DTO。
    /// - Throws: `FoundationModelsVehicleSpecClientError` または `CancellationError`。
    func extractSpecification(
        instructions: String,
        prompt: String
    ) async throws -> VehicleSpecificationExtractionOutput
}
