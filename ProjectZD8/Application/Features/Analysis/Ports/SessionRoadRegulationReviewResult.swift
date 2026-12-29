import Foundation

/// 1回の走行を交通規制データと照合した結果です。照合できない理由も値で表します。
nonisolated enum SessionRoadRegulationReviewResult: Equatable, Sendable {
    /// 照合結果と、走行軌跡から検出された通過都道府県の取得／更新状況をまとめた値です。
    nonisolated struct WithPrefectures: Equatable, Sendable {
        /// 照合の結果です。
        let result: SessionRoadRegulationReviewResult
        /// 通過都道府県の未取得・要更新状況です。位置軌跡が無い時は `.empty` です。
        let prefectureAvailability: SessionRoadRegulationPrefectureAvailability

        /// 照合結果と通過県状況の組を作ります。
        ///
        /// 責務: 照合結果と通過都道府県可用性を保持します。
        /// - Parameters:
        ///   - result: 照合の結果。
        ///   - prefectureAvailability: 通過都道府県の未取得・要更新状況。
        init(
            result: SessionRoadRegulationReviewResult,
            prefectureAvailability: SessionRoadRegulationPrefectureAvailability = .empty
        ) {
            self.result = result
            self.prefectureAvailability = prefectureAvailability
        }
    }

    /// 照合できました。
    case reviewed(SessionRoadRegulationReview)
    /// 位置の記録が無いため照合できません。
    case noTrack
    /// 交通規制データを取得していないため照合できません。
    case noRegulationData
}
