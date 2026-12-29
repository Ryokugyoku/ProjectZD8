import Foundation
import ZD8Domain

/// 交通規制の照合を画面へ公開する状態です。
nonisolated struct SessionRoadRegulationReviewState: Equatable, Sendable {
    /// 照合の対象のセッションの ID です。表示していない時は `nil` です。
    var sessionID: ConnectionSessionID?
    /// 表示の段階です。
    var status: SessionRoadRegulationReviewStatus = .idle
    /// 種類ごとのまとめです。
    var summaries: [SessionRoadRegulationReviewKindSummary] = []
    /// 種類ごとの一覧です。
    var sections: [SessionRoadRegulationReviewSection] = []
    /// 添える注記です。
    var notices: [SessionRoadRegulationReviewNotice] = []
    /// 出典と注意書きです。
    var attribution: SessionRoadRegulationReviewAttribution = .empty
    /// 一覧の絞り込みです。
    var filter: SessionRoadRegulationReviewFilter = .attention
    /// 選んでいる行の ID です。選んでいない時は `nil` です。
    var selectedRowID: Int?
    /// 走行ルートの表示へ送る重ね合わせです。
    var overlays: [RouteAnalysisOverlay] = []
    /// 走行軌跡上の未取得・要更新都道府県です。
    var prefectureAvailability: SessionRoadRegulationPrefectureAvailability = .empty
    /// 交通規制データ一括取得の進行状態です。
    var batchImport: SessionRoadRegulationBatchImportSnapshot = .idle

    /// 一括取得／更新案内または進捗カードを解析画面へ表示するかどうかを返します。
    ///
    /// 責務: 照合完了(`.loaded`)時および規制データ未取得(`.noRegulationData`)時の双方で、
    /// 未取得・要更新の通過県があるか、一括取得状態が待機以外であれば表示対象と判定します。
    var shouldShowBatchImportCard: Bool {
        guard status == .loaded || status == .noRegulationData else { return false }
        return prefectureAvailability.hasActionablePrefectures || batchImport.phase != .idle
    }

    /// 現在の未取得・要更新通過県を対象として一括取得を開始できるかどうかを返します。
    ///
    /// 責務: 照合結果が `.loaded` または `.noRegulationData` で対象県が存在し、
    /// かつ一括取得が進行中・中止待機中でない時だけ `true` を返します。
    var canStartBatchImport: Bool {
        guard status == .loaded || status == .noRegulationData else { return false }
        return prefectureAvailability.hasActionablePrefectures && !batchImport.isActive
    }

    /// 表示内容・選択・重ね合わせ・通過県案内を空にし、段階だけを更新します。
    ///
    /// 責務: セッション・絞り込み・一括取得の進行状態は保持したまま、指定の段階へ遷移させます。
    /// - Parameter newStatus: 新しい表示段階。
    mutating func clearForStatus(_ newStatus: SessionRoadRegulationReviewStatus) {
        self = SessionRoadRegulationReviewState(
            sessionID: sessionID,
            status: newStatus,
            filter: filter,
            batchImport: batchImport
        )
    }

    /// 照合完了時の内容と通過県状況を状態へ反映します。
    ///
    /// 責務: まとめ・注記・出典・一覧・選択解除・重ね合わせ・通過県状況を反映し、段階を `.loaded` にします。
    /// - Parameters:
    ///   - content: 結果から組み立てた表示内容。
    ///   - sections: 現在の絞り込みに応じた一覧。
    ///   - overlays: 重ね合わせ配列。
    ///   - availability: 通過都道府県の未取得・要更新状況。
    mutating func applyLoadedContent(
        _ content: SessionRoadRegulationReviewContent,
        sections: [SessionRoadRegulationReviewSection],
        overlays: [RouteAnalysisOverlay],
        availability: SessionRoadRegulationPrefectureAvailability
    ) {
        summaries = content.summaries
        notices = content.notices
        attribution = content.attribution
        self.sections = sections
        selectedRowID = nil
        self.overlays = overlays
        prefectureAvailability = availability
        status = .loaded
    }
}
