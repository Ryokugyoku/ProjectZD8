import Foundation

/// 取り込んだ交通規制データの版(1都道府県・1回の取り込み)を識別します。
nonisolated public struct RoadRegulationDatasetID: Hashable, Sendable {
    /// 版の UUID です。
    public let rawValue: UUID

    /// 各項目を指定して `RoadRegulationDatasetID` を生成します。
    ///
    /// 責務: 全保持項目を指定値で初期化します。
    public init(rawValue: UUID) {
        self.rawValue = rawValue
    }
}
