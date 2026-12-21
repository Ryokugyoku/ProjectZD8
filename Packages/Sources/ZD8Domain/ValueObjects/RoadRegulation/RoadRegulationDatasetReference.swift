import Foundation

/// 判定に使った規制データの版の参照です。
nonisolated public struct RoadRegulationDatasetReference: Equatable, Sendable {
    /// 都道府県。
    public let prefecture: JapanesePrefectureCode
    /// データの基準月。
    public let dataMonth: RoadRegulationDataMonth

    /// 各項目を指定して `RoadRegulationDatasetReference` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(
        prefecture: JapanesePrefectureCode,
        dataMonth: RoadRegulationDataMonth
    ) {
        self.prefecture = prefecture
        self.dataMonth = dataMonth
    }
}
