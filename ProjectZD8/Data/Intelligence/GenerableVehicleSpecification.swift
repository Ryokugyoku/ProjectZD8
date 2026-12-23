#if canImport(FoundationModels)
import Foundation
import FoundationModels

/// Apple `FoundationModels` の構造化出力として生成される車両諸元候補です（`sourceURL` は含めません）。
@Generable(description: "非PII車両テキストから抽出した車両諸元候補")
nonisolated struct GenerableVehicleSpecification: Equatable, Sendable {
    /// 抽出されたメーカー名です。
    @Guide(description: "車両メーカー名（例: Subaru, Toyota, Honda）。明示されていない場合は nil。")
    var manufacturer: String?

    /// 抽出された車種名です。
    @Guide(description: "車種名・車名（例: BRZ, GR86, Civic Type R）。明示されていない場合は nil。")
    var name: String?

    /// 抽出された車両型式コードです。
    @Guide(description: "車両型式（例: 3BA-ZD8, DBA-ZN6, FL5）。車台番号のシリアル数値や個人情報は含めないこと。不明なら nil。")
    var modelCode: String?

    /// 抽出されたエンジン型式です。
    @Guide(description: "エンジン型式（例: FA24, K20C, 2ZR-FXE）。不明なら nil。")
    var engineModel: String?

    /// 抽出された動力区分文字列です。
    @Guide(description: "動力区分（combustion, hybrid, plugInHybrid, batteryElectric, fuelCell, other のいずれか）。不明なら nil。")
    var powertrainRawValue: String?

    /// 抽出されたエネルギー源文字列の一覧です。
    @Guide(description: "エネルギー源配列（gasolinePremium, gasolineRegular, gasoline, diesel, lpg, cng, hydrogen, electricity, other のいずれか）。不明なら空配列。")
    var energySourceRawValues: [String]

    /// 抽出された燃料タンク容量（リットル）です。
    @Guide(description: "燃料タンク容量（リットル数値、10.0〜200.0 の範囲）。不明なら nil。")
    var tankCapacityLiters: Double?

    /// 抽出されたモデル年式（西暦）です。
    @Guide(description: "モデル年式（西暦 4 桁整数）。不明なら nil。")
    var modelYear: Int?

    /// SDK 非依存の中間出力 DTO へ変換します。
    ///
    /// 責務: `FoundationModels` の生成結果を後段の検証・PII 再フィルタ処理用 DTO へ写像します。
    /// - Returns: 中間出力 DTO。
    func toExtractionOutput() -> VehicleSpecificationExtractionOutput {
        VehicleSpecificationExtractionOutput(
            manufacturer: manufacturer,
            name: name,
            modelCode: modelCode,
            engineModel: engineModel,
            powertrainRawValue: powertrainRawValue,
            energySourceRawValues: energySourceRawValues,
            tankCapacityLiters: tankCapacityLiters,
            modelYear: modelYear
        )
    }
}
#endif
