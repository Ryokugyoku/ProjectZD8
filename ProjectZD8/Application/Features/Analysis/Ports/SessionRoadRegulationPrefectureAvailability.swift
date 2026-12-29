import Foundation
import ZD8Domain

/// 解析画面で案内する、走行軌跡上の未取得および要更新の都道府県一覧です。
nonisolated struct SessionRoadRegulationPrefectureAvailability: Equatable, Sendable {
    /// 未取得・要更新がともに無い空の状態です。
    static let empty = SessionRoadRegulationPrefectureAvailability()

    /// 走行軌跡から検出された通過県のうち、端末に有効なデータが無い都道府県（県コード昇順）。
    let missingPrefectureCodes: [JapanesePrefectureCode]
    /// 走行軌跡から検出された通過県のうち、確認済み一覧と公開の印が異なる要更新の都道府県（県コード昇順）。
    /// カタログ未確認・オフライン時は空配列（未確認扱い）となります。
    let outdatedPrefectureCodes: [JapanesePrefectureCode]

    /// 未取得県と要更新県を重複除去・県コード昇順へ正規化して生成します。
    ///
    /// 責務: 通過未取得県と要更新県を、重複なし・県コード昇順の安定した表現へ整えて保持します。
    /// - Parameters:
    ///   - missingPrefectureCodes: 未取得の通過都道府県。
    ///   - outdatedPrefectureCodes: 要更新の通過都道府県。
    init(
        missingPrefectureCodes: [JapanesePrefectureCode] = [],
        outdatedPrefectureCodes: [JapanesePrefectureCode] = []
    ) {
        self.missingPrefectureCodes = Array(Set(missingPrefectureCodes)).sorted()
        self.outdatedPrefectureCodes = Array(Set(outdatedPrefectureCodes)).sorted()
    }

    /// 取得または更新の対象となるすべての都道府県（重複除去・県コード昇順）です。
    var targetPrefectureCodes: [JapanesePrefectureCode] {
        Array(Set(missingPrefectureCodes + outdatedPrefectureCodes)).sorted()
    }

    /// 案内対象（未取得または要更新）が 1 県以上あるかどうかを返します。
    var hasActionablePrefectures: Bool {
        !missingPrefectureCodes.isEmpty || !outdatedPrefectureCodes.isEmpty
    }

    /// 未取得の通過県数です。
    var missingCount: Int {
        missingPrefectureCodes.count
    }

    /// 要更新の通過県数です。
    var outdatedCount: Int {
        outdatedPrefectureCodes.count
    }

    /// 対象全体の県数（重複除去後）です。
    var targetCount: Int {
        targetPrefectureCodes.count
    }
}
