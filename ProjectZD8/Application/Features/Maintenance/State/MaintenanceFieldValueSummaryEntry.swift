import Foundation
import ZD8Domain

/// 値のある入力項目1つの表示用要約です。
nonisolated struct MaintenanceFieldValueSummaryEntry: Equatable, Sendable {
    /// 項目IDです。
    let fieldID: MaintenanceFieldID
    /// 項目名のローカライズキーです。
    let fieldLocalizationKey: String
    /// 入力値です。
    let value: MaintenanceFieldValue
    /// 数値項目の単位記号です。
    let unitSymbol: String?
    /// 選択式の項目で選ばれた選択肢のローカライズキーです。値の順です。
    let optionLocalizationKeys: [String]
}
