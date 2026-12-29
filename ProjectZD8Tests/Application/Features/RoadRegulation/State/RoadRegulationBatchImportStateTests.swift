import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `RoadRegulationBatchImportState` と `RoadRegulationBatchImportTextKeys` の状態遷移・進捗計算・分類・文言選択を検証します。
@MainActor
final class RoadRegulationBatchImportStateTests: XCTestCase {
    private typealias Values = RoadRegulationTestValues

    /// 初期状態と非実行中の基本プロパティが仕様どおりであることを確かめます。
    ///
    /// 責務: `.idle` の各判定フラグと `overallProgress` の初期値を確認します。
    func testIdleStateDefaults() {
        let state = RoadRegulationBatchImportState.idle

        XCTAssertEqual(state.phase, .idle)
        XCTAssertFalse(state.isRunning)
        XCTAssertFalse(state.isActive)
        XCTAssertFalse(state.phase.isPartiallyFailed)
        XCTAssertEqual(state.totalCount, 0)
        XCTAssertEqual(state.completedCount, 0)
        XCTAssertEqual(state.currentStepNumber, 0)
        XCTAssertNil(state.currentPrefecture)
        XCTAssertNil(state.currentImportPhase)
        XCTAssertNil(state.failedPrefecture)
        XCTAssertNil(state.failureError)
        XCTAssertFalse(state.canRetry)
        XCTAssertFalse(state.hasPartialSuccess)
        XCTAssertEqual(state.overallProgress, 0, accuracy: 0.0001)
    }

    /// `begin` の正規化・二重開始抑止・一覧取得要否に応じた初期位相遷移を確かめます。
    ///
    /// 責務: 空配列拒否・昇順重複除去・実行中ガードが機能することを確認します。
    func testBeginNormalizesTargetsAndBlocksDuplicateStart() {
        var state = RoadRegulationBatchImportState.idle
        XCTAssertTrue(state.begin(prefectures: [], needsCatalogFetch: true).isEmpty)
        XCTAssertEqual(state.phase, .idle)

        let started = state.begin(
            prefectures: [Values.prefecture(47), Values.prefecture(13), Values.prefecture(47)],
            needsCatalogFetch: true
        )
        XCTAssertEqual(started, [Values.prefecture(13), Values.prefecture(47)])
        XCTAssertEqual(state.phase, .fetchingCatalog)
        XCTAssertTrue(state.isRunning)
        XCTAssertTrue(state.isActive)
        XCTAssertEqual(state.currentStepNumber, 1)
        XCTAssertEqual(state.overallProgress, 0, accuracy: 0.0001)

        // 実行中は二重開始しない
        XCTAssertTrue(state.begin(prefectures: [Values.prefecture(1)], needsCatalogFetch: false).isEmpty)

        // 一覧ありで開始した場合は最初の県の .preparing になる
        var direct = RoadRegulationBatchImportState.idle
        let directStarted = direct.begin(prefectures: [Values.prefecture(27)], needsCatalogFetch: false)
        XCTAssertEqual(directStarted, [Values.prefecture(27)])
        XCTAssertEqual(direct.phase, .importing(prefecture: Values.prefecture(27), detail: .preparing))
        XCTAssertEqual(direct.currentPrefecture, Values.prefecture(27))
        XCTAssertEqual(direct.currentImportPhase, .preparing)
    }

    /// イベント適用に伴う進捗計算・重複完了防御・全成功遷移を確かめます。
    ///
    /// 責務: `apply(_:)` による位相・完了県・残余県・`overallProgress` の更新を確認します。
    func testApplyEventsAdvancesProgressAndCompletes() {
        var state = RoadRegulationBatchImportState.idle
        let p13 = Values.prefecture(13)
        let p47 = Values.prefecture(47)
        _ = state.begin(prefectures: [p13, p47], needsCatalogFetch: true)

        state.apply(.fetchingCatalog)
        XCTAssertEqual(state.phase, .fetchingCatalog)
        state.apply(.catalogResolved(RoadRegulationSettingsModelHarness.catalog()))
        XCTAssertEqual(state.phase, .fetchingCatalog)

        state.apply(.prefectureStarted(p13, completedCount: 0, totalCount: 2))
        XCTAssertEqual(state.currentStepNumber, 1)
        state.apply(.prefectureProgress(p13, .activating))
        XCTAssertGreaterThan(state.overallProgress, 0)
        XCTAssertLessThan(state.overallProgress, 0.5)

        let dataset13 = Values.dataset(p13)
        state.apply(.prefectureCompleted(dataset13, completedCount: 1, totalCount: 2))
        // 同じ県の完了が再度届いても重複計上しない
        state.apply(.prefectureCompleted(dataset13, completedCount: 1, totalCount: 2))
        XCTAssertEqual(state.completedPrefectures, [p13])
        XCTAssertEqual(state.remainingPrefectures, [p47])

        state.apply(.prefectureStarted(p47, completedCount: 1, totalCount: 2))
        XCTAssertEqual(state.currentStepNumber, 2)
        let dataset47 = Values.dataset(p47)
        state.apply(.prefectureCompleted(dataset47, completedCount: 2, totalCount: 2))
        state.apply(.finished(.init(
            completedDatasets: [dataset13, dataset47],
            failure: nil,
            remainingPrefectures: [],
            resolvedCatalog: nil
        )))

        XCTAssertEqual(state.phase, .completed(completedCount: 2))
        XCTAssertFalse(state.isRunning)
        XCTAssertFalse(state.isActive)
        XCTAssertTrue(state.remainingPrefectures.isEmpty)
        XCTAssertEqual(state.overallProgress, 1, accuracy: 0.0001)
    }

    /// 部分失敗・中止待ち・結果閉鎖の各遷移と排他フラグを確かめます。
    ///
    /// 責務: `.partiallyFailed` / `.cancelling` / `dismissResult` の状態不変条件を確認します。
    func testPartialFailureCancellationAndDismissTransitions() {
        var state = RoadRegulationBatchImportState.idle
        let p1 = Values.prefecture(1)
        let p13 = Values.prefecture(13)
        let p47 = Values.prefecture(47)
        _ = state.begin(prefectures: [p1, p13, p47], needsCatalogFetch: false)

        let d1 = Values.dataset(p1)
        state.apply(.prefectureCompleted(d1, completedCount: 1, totalCount: 3))
        state.apply(.finished(.init(
            completedDatasets: [d1],
            failure: .init(prefecture: p13, error: .downloadFailed),
            remainingPrefectures: [p13, p47],
            resolvedCatalog: nil
        )))

        XCTAssertTrue(state.phase.isPartiallyFailed)
        XCTAssertEqual(state.failedPrefecture, p13)
        XCTAssertEqual(state.failureError, .downloadFailed)
        XCTAssertTrue(state.canRetry)
        XCTAssertTrue(state.hasPartialSuccess)
        XCTAssertEqual(state.overallProgress, 1.0 / 3.0, accuracy: 0.0001)

        // 非実行中なので beginCancellation は無視され、dismissResult は有効
        state.beginCancellation()
        XCTAssertTrue(state.phase.isPartiallyFailed)
        state.dismissResult()
        XCTAssertEqual(state, .idle)

        // 実行中の中止待ちは isActive == true、isRunning == false になり dismissResult を拒否する
        _ = state.begin(prefectures: [p13], needsCatalogFetch: false)
        state.beginCancellation()
        XCTAssertEqual(state.phase, .cancelling)
        XCTAssertFalse(state.isRunning)
        XCTAssertTrue(state.isActive)
        state.dismissResult()
        XCTAssertEqual(state.phase, .cancelling)

        state.finishCancellation()
        XCTAssertEqual(state, .idle)
    }

    /// 要更新県の抽出と、通過県の未取得・要更新分類（オフライン時の空 `outdated` 含む）を確かめます。
    ///
    /// 責務: `updatablePrefectures` と `classifyPrefectures` の公開印比較およびオフライン制約を確認します。
    func testUpdatableAndClassifyPrefecturesRespectCatalogAndOfflineConstraint() {
        let p1 = Values.prefecture(1)
        let p13 = Values.prefecture(13)
        let p27 = Values.prefecture(27)
        let p47 = Values.prefecture(47)

        let stale1 = Values.dataset(p1, stamp: "202610010000")
        let current13 = Values.dataset(p13, stamp: Values.publicationStamp)
        let notInCatalog2 = Values.dataset(Values.prefecture(2), stamp: "202610010000")
        let datasets = [stale1, current13, notInCatalog2]
        let catalog = RoadRegulationSettingsModelHarness.catalog() // 1, 13, 27, 47

        // カタログ未確認時は要更新は常に空
        XCTAssertTrue(RoadRegulationBatchImportState.updatablePrefectures(from: datasets, catalog: nil).isEmpty)
        let offline = RoadRegulationBatchImportState.classifyPrefectures(
            detected: [p1, p13, p27, p47],
            datasets: datasets,
            catalog: nil
        )
        XCTAssertEqual(offline.missing, [p27, p47])
        XCTAssertTrue(offline.outdated.isEmpty)
        XCTAssertEqual(offline.allTargets, [p27, p47])
        XCTAssertTrue(offline.hasTargets)

        // カタログ確認済み時は公開の印不一致かつ通過県のみ outdated に含まれる
        XCTAssertEqual(RoadRegulationBatchImportState.updatablePrefectures(from: datasets, catalog: catalog), [p1])
        let online = RoadRegulationBatchImportState.classifyPrefectures(
            detected: [p1, p13, p47],
            datasets: datasets,
            catalog: catalog
        )
        XCTAssertEqual(online.missing, [p47])
        XCTAssertEqual(online.outdated, [p1])
        XCTAssertEqual(online.allTargets, [p1, p47])

        // すべて最新取得済みなら対象なし
        let none = RoadRegulationBatchImportState.classifyPrefectures(
            detected: [p13],
            datasets: datasets,
            catalog: catalog
        )
        XCTAssertFalse(none.hasTargets)
        XCTAssertTrue(none.allTargets.isEmpty)
    }

    /// `RoadRegulationBatchImportTextKeys` が全案内種別と全位相の文言キーを正しく返すことを確かめます。
    ///
    /// 責務: 案内カード・進捗・部分失敗・設定画面一括更新のキー選択を網羅します。
    func testTextKeysSelectExpectedKeysAcrossAllStates() {
        let keys = RoadRegulationBatchImportTextKeys()

        XCTAssertNil(keys.guideKind(missingCount: 0, outdatedCount: 0))
        XCTAssertEqual(keys.guideKind(missingCount: 2, outdatedCount: 0), .missingOnly)
        XCTAssertEqual(keys.guideKind(missingCount: 0, outdatedCount: 1), .outdatedOnly)
        XCTAssertEqual(keys.guideKind(missingCount: 1, outdatedCount: 1), .mixed)

        for kind: RoadRegulationBatchImportTextKeys.GuideKind in [.missingOnly, .outdatedOnly, .mixed] {
            XCTAssertTrue(keys.guideTitleKey(for: kind).hasPrefix("road_regulation.batch.guide."))
            XCTAssertTrue(keys.guideMessageKey(for: kind).hasPrefix("road_regulation.batch.guide."))
            XCTAssertTrue(keys.guideActionKey(for: kind).hasPrefix("road_regulation.batch.guide."))
        }

        XCTAssertNil(keys.statusKey(for: .idle))
        XCTAssertNil(keys.failureErrorKey(for: .idle))
        XCTAssertNil(keys.retryActionKey(for: .idle))
        XCTAssertNil(keys.partialKeptNoticeKey(for: .idle))

        var state = RoadRegulationBatchImportState.idle
        _ = state.begin(prefectures: [Values.prefecture(1), Values.prefecture(13)], needsCatalogFetch: true)
        XCTAssertEqual(keys.statusKey(for: state), "road_regulation.batch.progress.fetching_catalog")

        state.apply(.prefectureStarted(Values.prefecture(1), completedCount: 0, totalCount: 2))
        XCTAssertEqual(keys.statusKey(for: state), "road_regulation.phase.preparing")

        state.beginCancellation()
        XCTAssertEqual(keys.statusKey(for: state), "road_regulation.batch.progress.cancelling")
        state.finishCancellation()

        // カタログ失敗（先行完了なし）
        _ = state.begin(prefectures: [Values.prefecture(1), Values.prefecture(13)], needsCatalogFetch: true)
        state.apply(.finished(.init(
            completedDatasets: [],
            failure: .init(prefecture: nil, error: .catalogUnavailable),
            remainingPrefectures: [Values.prefecture(1), Values.prefecture(13)],
            resolvedCatalog: nil
        )))
        XCTAssertEqual(keys.statusKey(for: state), "road_regulation.batch.failure.catalog_title")
        XCTAssertEqual(keys.failureErrorKey(for: state), "road_regulation.error.catalog_unavailable")
        XCTAssertEqual(keys.retryActionKey(for: state), "road_regulation.batch.failure.retry_all")
        XCTAssertNil(keys.partialKeptNoticeKey(for: state))

        // 途中県失敗（先行完了あり）
        let d1 = Values.dataset(Values.prefecture(1))
        var partial = RoadRegulationBatchImportState.idle
        _ = partial.begin(prefectures: [Values.prefecture(1), Values.prefecture(13)], needsCatalogFetch: false)
        partial.apply(.prefectureCompleted(d1, completedCount: 1, totalCount: 2))
        partial.apply(.finished(.init(
            completedDatasets: [d1],
            failure: .init(prefecture: Values.prefecture(13), error: .downloadFailed),
            remainingPrefectures: [Values.prefecture(13)],
            resolvedCatalog: nil
        )))
        XCTAssertEqual(keys.statusKey(for: partial), "road_regulation.batch.failure.prefecture_title")
        XCTAssertEqual(keys.retryActionKey(for: partial), "road_regulation.batch.failure.retry_remaining")
        XCTAssertEqual(keys.partialKeptNoticeKey(for: partial), "road_regulation.batch.failure.partial_kept")

        partial.phase = .completed(completedCount: 2)
        XCTAssertEqual(keys.statusKey(for: partial), "road_regulation.batch.completed.title")
        XCTAssertEqual(keys.prefectureNameKey(for: Values.prefecture(1)), "road_regulation.prefecture.01")
        XCTAssertEqual(keys.settingsUpdateAllButtonKey(), "road_regulation.batch.settings.update_all")
        XCTAssertEqual(keys.settingsUpdatingProgressKey(), "road_regulation.batch.settings.updating_progress")
        XCTAssertEqual(keys.cancelButtonKey(), "road_regulation.data.cancel")
    }
}
