import Foundation

/// 交通規制データの管理画面の「更新を確認」および一括更新の欄に出す内容です(SwiftUI に依存しない純粋型)。
///
/// - 確認中・一括取り込み中は「更新を確認」ボタンを押せません。それ以外は押せます。
/// - 状態の文言は、未確認なら出しません(ボタンの文言と同じになるため)。確認中・確認済み・失敗なら出します。
/// - 失敗の時だけ、警告として強調します。
/// - 更新がある都道府県が1件以上あり、一括進行中・失敗停止中でない時は一括更新ボタンを出します。
nonisolated struct RoadRegulationCatalogHeaderContent: Equatable, Sendable {
    /// 「更新を確認」ボタンの文言キー。
    static let buttonKey = "road_regulation.data.check_updates"
    /// 「更新がある都道府県を一括更新」ボタンの文言キー。
    static let batchUpdateButtonKey = "road_regulation.batch.settings.update_all"

    /// 「更新を確認」ボタンを押せるか。
    let canCheck: Bool
    /// 確認の途中か(進行中の表示を出す)。
    let isChecking: Bool
    /// 状態の文言キー。未確認なら `nil`。
    let statusKey: String?
    /// 確認に失敗したか(警告として強調する)。
    let isFailure: Bool
    /// 更新がある都道府県の数。
    let updatableCount: Int
    /// 一括更新ボタンを表示するか。
    let showsBatchUpdate: Bool
    /// 一括更新ボタンを押せるか。
    let canBatchUpdate: Bool
    /// 一括取り込みの状態(進捗・中止・再試行表示用)。
    let batchImport: RoadRegulationBatchImportState
    /// 一括取り込みの状態見出しキー。待機中なら `nil`。
    let batchStatusKey: String?
    /// 一括取り込みの失敗詳細文言キー。失敗停止中でなければ `nil`。
    let batchFailureErrorKey: String?
    /// 一括取り込みの再試行ボタン文言キー。再試行不可なら `nil`。
    let batchRetryActionKey: String?
    /// 部分失敗時に完了済み県を保持している注記の文言キー。該当しなければ `nil`。
    let batchPartialKeptNoticeKey: String?

    /// 一覧の確認の状態と一括更新の状態から内容を決めます。
    ///
    /// 責務: 確認の状態と要更新件数・一括取り込み状態ごとに、各ボタンの可否・表示・文言キーを決めます。
    /// - Parameters:
    ///   - status: 一覧の確認の状態。
    ///   - updatableCount: 更新がある都道府県の数。
    ///   - batchImport: 一括取り込みの状態。
    ///   - isSingleImporting: 単県の取り込みが進行中か。
    ///   - textKeys: 設定画面の文言キー選択器。
    ///   - batchTextKeys: 一括取り込みの文言キー選択器。
    init(
        status: RoadRegulationCatalogCheckStatus,
        updatableCount: Int = 0,
        batchImport: RoadRegulationBatchImportState = .idle,
        isSingleImporting: Bool = false,
        textKeys: RoadRegulationSettingsTextKeys = .init(),
        batchTextKeys: RoadRegulationBatchImportTextKeys = .init()
    ) {
        let checking = status == .checking
        canCheck = !checking && !batchImport.isActive
        isChecking = checking
        switch status {
        case .notChecked:
            (statusKey, isFailure) = (nil, false)
        case .checking, .checked:
            (statusKey, isFailure) = (textKeys.catalogStatusKey(for: status), false)
        case .failed:
            (statusKey, isFailure) = (textKeys.catalogStatusKey(for: status), true)
        }
        let normalizedCount = max(0, updatableCount)
        self.updatableCount = normalizedCount
        let showsUpdate = normalizedCount > 0 && !batchImport.isActive && !batchImport.phase.isPartiallyFailed
        showsBatchUpdate = showsUpdate
        canBatchUpdate = showsUpdate && !checking && !isSingleImporting
        self.batchImport = batchImport
        batchStatusKey = batchTextKeys.statusKey(for: batchImport)
        batchFailureErrorKey = batchTextKeys.failureErrorKey(for: batchImport)
        batchRetryActionKey = batchTextKeys.retryActionKey(for: batchImport)
        batchPartialKeptNoticeKey = batchTextKeys.partialKeptNoticeKey(for: batchImport)
    }

    /// 設定画面の状態全体から内容を作ります。
    ///
    /// 責務: `RoadRegulationSettingsState` から一覧・要更新数・単県/一括取り込み状態を取り出して組み立てます。
    /// - Parameters:
    ///   - state: 管理画面の現在の状態。
    ///   - textKeys: 設定画面の文言キー選択器。
    ///   - batchTextKeys: 一括取り込みの文言キー選択器。
    init(
        state: RoadRegulationSettingsState,
        textKeys: RoadRegulationSettingsTextKeys = .init(),
        batchTextKeys: RoadRegulationBatchImportTextKeys = .init()
    ) {
        self.init(
            status: state.catalogStatus,
            updatableCount: state.updatablePrefectures.count,
            batchImport: state.batchImport,
            isSingleImporting: state.importingPrefecture != nil,
            textKeys: textKeys,
            batchTextKeys: batchTextKeys
        )
    }
}
