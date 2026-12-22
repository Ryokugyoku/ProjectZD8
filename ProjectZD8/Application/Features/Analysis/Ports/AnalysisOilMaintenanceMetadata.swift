import Foundation

/// 整備記録（`engine.lubrication.engine_oil`）から抽出したオイル粘度・規格メタデータです。
nonisolated struct AnalysisOilMaintenanceMetadata: Equatable, Sendable {
    /// オイル整備を実施した日時です。
    let performedAt: Date
    /// 入力された粘度コード（例: `"0w20"`, `"5w40"`）です。
    let viscosityCode: String?
    /// 入力されたオイル規格・種別（例: `"API SP"`, `"ESTER"`）です。
    let oilStandard: String?
    /// 入力された製品名です。
    let productName: String?
    /// 入力された仕様メモです。
    let specification: String?

    /// オイル整備メタデータを生成します。
    ///
    /// 責務: 熱マネジメントの自動しきい値プリセット解決に必要なオイル仕様項目を保持します。
    init(
        performedAt: Date,
        viscosityCode: String? = nil,
        oilStandard: String? = nil,
        productName: String? = nil,
        specification: String? = nil
    ) {
        self.performedAt = performedAt
        self.viscosityCode = viscosityCode
        self.oilStandard = oilStandard
        self.productName = productName
        self.specification = specification
    }
}
