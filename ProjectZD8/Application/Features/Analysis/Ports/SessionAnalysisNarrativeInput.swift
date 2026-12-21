import Foundation
import ZD8Domain

/// 単一セッション AI サマリー生成へ渡す、個人識別情報・生 GPS 座標・自由記述を遮断した安全な入力 DTO です。
nonisolated struct SessionAnalysisNarrativeInput: Equatable, Sendable {
    /// `VehiclePowertrainKind` と `VehicleEnergySource` の一般分類のみを表す車両区分ラベルです。
    let vehicleClassificationLabel: String
    /// 決定論的に判定された走行タイプキーです（例: `analysis.driving_type.highwayCruising`）。
    let drivingTypeKey: String
    /// セッションの記録時間（分）です。
    let durationMinutes: Int
    /// セッションの走行距離（km）です（取得不可時は `nil`）。
    let distanceKilometers: Double?
    /// 5 系統別および全体の PID 取得カバレッジ要約です。
    let coverageSummary: NarrativeCoverageSummary
    /// 5 系統に属する主要指標等の数値統計要約一覧です。
    let systemFacts: [NarrativeSystemFact]
    /// 実ログ時刻へジャンプ可能な決定論的注目イベント一覧です。
    let highlightEvents: [NarrativeHighlightFact]
    /// 生 GPS 座標や地名を含まない数値環境要約です。
    let environmentHeadline: NarrativeEnvironmentHeadline?

    /// 単一セッション AI サマリー入力を生成します。
    ///
    /// 責務: 個人識別情報を含まない車両一般分類・統計・注目イベント・環境数値要約のみを AI 入力へ固定します。
    init(
        vehicleClassificationLabel: String,
        drivingTypeKey: String,
        durationMinutes: Int,
        distanceKilometers: Double?,
        coverageSummary: NarrativeCoverageSummary,
        systemFacts: [NarrativeSystemFact],
        highlightEvents: [NarrativeHighlightFact],
        environmentHeadline: NarrativeEnvironmentHeadline? = nil
    ) {
        self.vehicleClassificationLabel = vehicleClassificationLabel
        self.drivingTypeKey = drivingTypeKey
        self.durationMinutes = durationMinutes
        self.distanceKilometers = distanceKilometers
        self.coverageSummary = coverageSummary
        self.systemFacts = systemFacts
        self.highlightEvents = highlightEvents
        self.environmentHeadline = environmentHeadline
    }

    /// 動力構成とエネルギー源のみから、PII を一切含まない一般車両分類ラベルを生成します。
    ///
    /// 責務: 車名・型式・VIN・自由記述メモを参照せず、列挙値のみから安全な車両区分文字列を組み立てます。
    /// - Parameters:
    ///   - powertrain: 車両の動力構成。
    ///   - energySources: 車両のエネルギー源一覧。
    /// - Returns: 一般分類のみを表す文字列。
    static func makeVehicleClassificationLabel(
        powertrain: VehiclePowertrainKind,
        energySources: [VehicleEnergySource]
    ) -> String {
        let powertrainLabel = powertrainLabels[powertrain] ?? powertrain.rawValue
        let sourceLabels = energySources.compactMap { energySourceLabels[$0] }
        if sourceLabels.isEmpty {
            return powertrainLabel
        }
        return "\(powertrainLabel)（\(sourceLabels.joined(separator: "・"))）"
    }

    /// 動力構成列挙値から一般分類名への対応表です。
    private static let powertrainLabels: [VehiclePowertrainKind: String] = [
        .combustion: "内燃機関車両",
        .hybrid: "ハイブリッド車両",
        .plugInHybrid: "プラグインハイブリッド車両",
        .batteryElectric: "電気自動車",
        .fuelCell: "燃料電池車両",
        .other: "その他パワートレイン車両"
    ]

    /// エネルギー源列挙値から一般分類名への対応表です。
    private static let energySourceLabels: [VehicleEnergySource: String] = [
        .gasoline: "ガソリン",
        .gasolinePremium: "ハイオクガソリン",
        .gasolineRegular: "レギュラーガソリン",
        .diesel: "軽油",
        .lpg: "LPG",
        .cng: "CNG",
        .hydrogen: "水素",
        .electricity: "電力",
        .other: "その他エネルギー"
    ]
}
