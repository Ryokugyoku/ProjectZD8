import Foundation
import ZD8Domain

/// 解析画面および設定画面で共有する、交通規制データ一括取得の文言キーを選ぶ純粋型です(SwiftUI に依存しません)。
///
/// キー文字列だけを返し、View 側で `LocalizedStringKey` に変換して表示します。
/// 単県取り込みの段階(`road_regulation.phase.*`)やエラー(`road_regulation.error.*`)のキーは `RoadRegulationSettingsTextKeys` に委譲します。
nonisolated struct RoadRegulationBatchImportTextKeys: Sendable {
    /// 解析画面の通過県案内の種類です。
    nonisolated enum GuideKind: Equatable, Sendable {
        /// 未取得の通過県のみがある。
        case missingOnly
        /// 取得済みだが更新がある通過県のみがある。
        case outdatedOnly
        /// 未取得と要更新の両方がある。
        case mixed
    }

    /// 共通の単県文言キー選択器。
    private let settingsKeys = RoadRegulationSettingsTextKeys()

    /// 状態を持たない文言キー選択器を作ります。
    ///
    /// 責務: 文言キーの選択器を構築します。
    init() {}

    /// 未取得数・要更新数から案内の種類を選びます。
    ///
    /// 責務: どちらも 0 件なら `nil` を返し、内訳に応じて未取得のみ・要更新のみ・混在を選びます。
    /// - Parameters:
    ///   - missingCount: 未取得の通過県数。
    ///   - outdatedCount: 要更新の通過県数。
    /// - Returns: 案内の種類。対象が0件なら `nil`。
    func guideKind(missingCount: Int, outdatedCount: Int) -> GuideKind? {
        switch (missingCount > 0, outdatedCount > 0) {
        case (true, true): .mixed
        case (true, false): .missingOnly
        case (false, true): .outdatedOnly
        case (false, false): nil
        }
    }

    /// 案内の見出し文言キーを返します。
    ///
    /// 責務: 案内の種類ごとの見出しキーを返します。
    /// - Parameter kind: 案内の種類。
    /// - Returns: `road_regulation.batch.guide.*.title` のキー。
    func guideTitleKey(for kind: GuideKind) -> String {
        switch kind {
        case .missingOnly: "road_regulation.batch.guide.missing.title"
        case .outdatedOnly: "road_regulation.batch.guide.outdated.title"
        case .mixed: "road_regulation.batch.guide.mixed.title"
        }
    }

    /// 案内の説明文の文言キーを返します。
    ///
    /// 責務: 案内の種類ごとの補足説明キーを返します。
    /// - Parameter kind: 案内の種類。
    /// - Returns: `road_regulation.batch.guide.*.message` のキー。
    func guideMessageKey(for kind: GuideKind) -> String {
        switch kind {
        case .missingOnly: "road_regulation.batch.guide.missing.message"
        case .outdatedOnly: "road_regulation.batch.guide.outdated.message"
        case .mixed: "road_regulation.batch.guide.mixed.message"
        }
    }

    /// 一括取得・更新ボタンの文言キーを返します。
    ///
    /// 責務: 案内の種類に応じた操作ボタンの文言キーを返します。
    /// - Parameter kind: 案内の種類。
    /// - Returns: `road_regulation.batch.guide.*.action` のキー。
    func guideActionKey(for kind: GuideKind) -> String {
        switch kind {
        case .missingOnly: "road_regulation.batch.guide.missing.action"
        case .outdatedOnly: "road_regulation.batch.guide.outdated.action"
        case .mixed: "road_regulation.batch.guide.mixed.action"
        }
    }

    /// 一括取り込み状態の現在の見出し・段階キーを返します。
    ///
    /// 責務: 待機中は `nil`、進行中は段階キー、中止待ち・失敗・完了はそれぞれ対応する状態キーを返します。
    /// - Parameter state: 一括取り込みの状態。
    /// - Returns: 状態を表す文言キー。待機中なら `nil`。
    func statusKey(for state: RoadRegulationBatchImportState) -> String? {
        switch state.phase {
        case .idle:
            return nil
        case .fetchingCatalog:
            return "road_regulation.batch.progress.fetching_catalog"
        case let .importing(_, detail):
            return settingsKeys.phaseKey(for: detail)
        case .cancelling:
            return "road_regulation.batch.progress.cancelling"
        case let .partiallyFailed(failedPrefecture, _):
            return failedPrefecture == nil
                ? "road_regulation.batch.failure.catalog_title"
                : "road_regulation.batch.failure.prefecture_title"
        case .completed:
            return "road_regulation.batch.completed.title"
        }
    }

    /// 失敗停止時の詳細エラー文言キーを返します。
    ///
    /// 責務: 失敗停止中のエラーを単県と同じ `road_regulation.error.*` キーへ変換します。
    /// - Parameter state: 一括取り込みの状態。
    /// - Returns: エラー文言キー。失敗停止中でなければ `nil`。
    func failureErrorKey(for state: RoadRegulationBatchImportState) -> String? {
        state.failureError.map(settingsKeys.errorKey(for:))
    }

    /// 失敗停止時の再試行ボタン文言キーを返します。
    ///
    /// 責務: 再試行可能な時だけ、先行完了県の有無に応じて「残りを再試行」または「再試行」のキーを返します。
    /// - Parameter state: 一括取り込みの状態。
    /// - Returns: 再試行ボタンの文言キー。再試行不可なら `nil`。
    func retryActionKey(for state: RoadRegulationBatchImportState) -> String? {
        guard state.canRetry else { return nil }
        return state.hasPartialSuccess
            ? "road_regulation.batch.failure.retry_remaining"
            : "road_regulation.batch.failure.retry_all"
    }

    /// 一部県が保存済みであることを示す注記の文言キーを返します。
    ///
    /// 責務: 部分失敗かつ1県以上の成功が保持されている時だけ注記キーを返します。
    /// - Parameter state: 一括取り込みの状態。
    /// - Returns: 保持注記の文言キー。該当しなければ `nil`。
    func partialKeptNoticeKey(for state: RoadRegulationBatchImportState) -> String? {
        guard state.phase.isPartiallyFailed, state.hasPartialSuccess else { return nil }
        return "road_regulation.batch.failure.partial_kept"
    }

    /// 都道府県名の文言キーを返します。
    ///
    /// 責務: 既存の `road_regulation.prefecture.01`〜`47` キーを組み立てます。
    /// - Parameter prefecture: 都道府県コード。
    /// - Returns: 都道府県名の文言キー。
    func prefectureNameKey(for prefecture: JapanesePrefectureCode) -> String {
        "road_regulation.prefecture.\(prefecture.twoDigitText)"
    }

    /// 設定画面の一括更新ボタンの文言キーを返します。
    ///
    /// 責務: 「更新がある都道府県を一括更新」ボタン用のキーを返します。
    /// - Returns: 一括更新ボタンの文言キー。
    func settingsUpdateAllButtonKey() -> String {
        "road_regulation.batch.settings.update_all"
    }

    /// 設定画面の一括更新進捗見出しの文言キーを返します。
    ///
    /// 責務: 設定画面ヘッダの一括更新中サマリー用のキーを返します。
    /// - Returns: 一括更新中サマリーの文言キー。
    func settingsUpdatingProgressKey() -> String {
        "road_regulation.batch.settings.updating_progress"
    }

    /// 中止ボタンの文言キーを返します。
    ///
    /// 責務: 既存の中止ボタンキーを返します。
    /// - Returns: `road_regulation.data.cancel`。
    func cancelButtonKey() -> String {
        "road_regulation.data.cancel"
    }
}
