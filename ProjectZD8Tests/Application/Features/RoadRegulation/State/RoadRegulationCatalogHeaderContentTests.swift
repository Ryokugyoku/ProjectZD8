import Foundation
import XCTest
@testable import ProjectZD8

/// `RoadRegulationCatalogHeaderContent` が、確認の状態ごとにボタンの可否・進行中・状態の文言キー・失敗の印を決めることを検証します。
@MainActor
final class RoadRegulationCatalogHeaderContentTests: XCTestCase {
    private let keys = RoadRegulationSettingsTextKeys()

    /// 全エラーの値です。
    private static let allErrors: [RoadRegulationImportError] = [
        .catalogUnavailable, .catalogFormatChanged, .prefectureNotInCatalog, .downloadFailed, .archiveInvalid,
        .csvFormatChanged, .noRegulationsInArchive, .insufficientStorage, .storageUnavailable,
    ]

    /// ボタンの文言キーは「更新を確認」です。
    ///
    /// 責務: `buttonKey` の値を確認します。
    func testButtonKey() {
        XCTAssertEqual(RoadRegulationCatalogHeaderContent.buttonKey, "road_regulation.data.check_updates")
    }

    /// 未確認は、押せて、進行中でなく、状態の文言も失敗の印も無い。
    ///
    /// 責務: `.notChecked` の内容を確認します。
    func testNotChecked() {
        let content = RoadRegulationCatalogHeaderContent(status: .notChecked, textKeys: keys)

        XCTAssertTrue(content.canCheck)
        XCTAssertFalse(content.isChecking)
        XCTAssertNil(content.statusKey)
        XCTAssertFalse(content.isFailure)
    }

    /// 確認中は、押せず、進行中で、「確認中」の文言を出し、失敗ではない。
    ///
    /// 責務: `.checking` の内容を確認します。
    func testChecking() {
        let content = RoadRegulationCatalogHeaderContent(status: .checking, textKeys: keys)

        XCTAssertFalse(content.canCheck)
        XCTAssertTrue(content.isChecking)
        XCTAssertEqual(content.statusKey, "road_regulation.data.checking")
        XCTAssertFalse(content.isFailure)
    }

    /// 確認済みは、押せて、進行中でなく、「確認済み」の文言を出し、失敗ではない。
    ///
    /// 責務: `.checked` の内容を確認します。
    func testChecked() {
        let catalog = RoadRegulationTestValues.catalog([RoadRegulationTestValues.prefecture(13)])
        let content = RoadRegulationCatalogHeaderContent(
            status: .checked(at: RoadRegulationTestValues.fixedNow, catalog: catalog), textKeys: keys
        )

        XCTAssertTrue(content.canCheck)
        XCTAssertFalse(content.isChecking)
        XCTAssertEqual(content.statusKey, "road_regulation.data.checked")
        XCTAssertFalse(content.isFailure)
    }

    /// 失敗は、全エラーで、押せて、進行中でなく、そのエラーの文言キーを出し、失敗の印が付く。
    ///
    /// 責務: `.failed` の内容を全エラーで確認します。
    func testFailedForEveryError() {
        for error in Self.allErrors {
            let content = RoadRegulationCatalogHeaderContent(status: .failed(error), textKeys: keys)
            let key = content.statusKey ?? ""

            XCTAssertTrue(content.canCheck, "\(error)")
            XCTAssertFalse(content.isChecking, "\(error)")
            XCTAssertTrue(key.hasPrefix("road_regulation.error."), "\(error): \(key)")
            XCTAssertEqual(key, keys.errorKey(for: error), "\(error)")
            XCTAssertTrue(content.isFailure, "\(error)")
        }
    }

    /// 失敗のキーはエラーごとに異なります。
    ///
    /// 責務: エラー違いが同じ文言に潰れないことを確認します。
    func testFailedKeysAreDistinct() {
        let all = Self.allErrors.compactMap { RoadRegulationCatalogHeaderContent(status: .failed($0), textKeys: keys).statusKey }

        XCTAssertEqual(Set(all).count, Self.allErrors.count)
    }

    /// 既定の文言キーの選択器でも同じ内容になります。
    ///
    /// 責務: `textKeys` の既定値を確認します。
    func testDefaultTextKeys() {
        XCTAssertEqual(
            RoadRegulationCatalogHeaderContent(status: .checking),
            RoadRegulationCatalogHeaderContent(status: .checking, textKeys: keys)
        )
    }

    /// 一括更新ボタンの文言キーを返します。
    ///
    /// 責務: `batchUpdateButtonKey` の定数値を確認します。
    func testBatchUpdateButtonKey() {
        XCTAssertEqual(RoadRegulationCatalogHeaderContent.batchUpdateButtonKey, "road_regulation.batch.settings.update_all")
    }

    /// 要更新数・確認中・単県取り込み中・一括進行中/失敗停止中に応じて一括更新ボタンの表示と押下可否が決まります。
    ///
    /// 責務: `updatableCount`、`showsBatchUpdate`、`canBatchUpdate`、`canCheck` の全分岐を検証します。
    func testBatchUpdateVisibilityAndAvailability() {
        let zero = RoadRegulationCatalogHeaderContent(status: .notChecked, updatableCount: 0, textKeys: keys)
        XCTAssertEqual(zero.updatableCount, 0)
        XCTAssertFalse(zero.showsBatchUpdate)
        XCTAssertFalse(zero.canBatchUpdate)

        let negative = RoadRegulationCatalogHeaderContent(status: .notChecked, updatableCount: -2, textKeys: keys)
        XCTAssertEqual(negative.updatableCount, 0)
        XCTAssertFalse(negative.showsBatchUpdate)

        let ready = RoadRegulationCatalogHeaderContent(status: .notChecked, updatableCount: 2, textKeys: keys)
        XCTAssertEqual(ready.updatableCount, 2)
        XCTAssertTrue(ready.showsBatchUpdate)
        XCTAssertTrue(ready.canBatchUpdate)

        let checking = RoadRegulationCatalogHeaderContent(status: .checking, updatableCount: 2, textKeys: keys)
        XCTAssertTrue(checking.showsBatchUpdate)
        XCTAssertFalse(checking.canBatchUpdate)
        XCTAssertFalse(checking.canCheck)

        let singleImporting = RoadRegulationCatalogHeaderContent(
            status: .notChecked, updatableCount: 2, isSingleImporting: true, textKeys: keys
        )
        XCTAssertTrue(singleImporting.showsBatchUpdate)
        XCTAssertFalse(singleImporting.canBatchUpdate)

        let activeBatch = RoadRegulationBatchImportState(phase: .fetchingCatalog)
        let duringBatch = RoadRegulationCatalogHeaderContent(
            status: .notChecked, updatableCount: 2, batchImport: activeBatch, textKeys: keys
        )
        XCTAssertFalse(duringBatch.showsBatchUpdate)
        XCTAssertFalse(duringBatch.canBatchUpdate)
        XCTAssertFalse(duringBatch.canCheck)

        let cancellingBatch = RoadRegulationBatchImportState(phase: .cancelling)
        let duringCancel = RoadRegulationCatalogHeaderContent(
            status: .notChecked, updatableCount: 2, batchImport: cancellingBatch, textKeys: keys
        )
        XCTAssertFalse(duringCancel.showsBatchUpdate)
        XCTAssertFalse(duringCancel.canBatchUpdate)
        XCTAssertFalse(duringCancel.canCheck)

        let failedBatch = RoadRegulationBatchImportState(phase: .partiallyFailed(failedPrefecture: nil, error: .catalogUnavailable))
        let afterFailure = RoadRegulationCatalogHeaderContent(
            status: .notChecked, updatableCount: 2, batchImport: failedBatch, textKeys: keys
        )
        XCTAssertFalse(afterFailure.showsBatchUpdate)
        XCTAssertFalse(afterFailure.canBatchUpdate)
        XCTAssertTrue(afterFailure.canCheck)

        let completedBatch = RoadRegulationBatchImportState(phase: .completed(completedCount: 2))
        let afterCompleted = RoadRegulationCatalogHeaderContent(
            status: .notChecked, updatableCount: 2, batchImport: completedBatch, textKeys: keys
        )
        XCTAssertTrue(afterCompleted.showsBatchUpdate)
        XCTAssertTrue(afterCompleted.canBatchUpdate)
        XCTAssertTrue(afterCompleted.canCheck)
    }

    /// 一括取り込み状態の各位相に応じて進捗・失敗・再試行・部分保持の文言キーが切り替わります。
    ///
    /// 責務: `batchStatusKey`、`batchFailureErrorKey`、`batchRetryActionKey`、`batchPartialKeptNoticeKey` を検証します。
    func testBatchStatusRetryAndPartialKeptProperties() {
        let tokyo = RoadRegulationTestValues.prefecture(13)
        let osaka = RoadRegulationTestValues.prefecture(27)

        let idle = RoadRegulationCatalogHeaderContent(status: .notChecked, textKeys: keys)
        XCTAssertNil(idle.batchStatusKey)
        XCTAssertNil(idle.batchFailureErrorKey)
        XCTAssertNil(idle.batchRetryActionKey)
        XCTAssertNil(idle.batchPartialKeptNoticeKey)

        let fetching = RoadRegulationCatalogHeaderContent(
            status: .notChecked, batchImport: RoadRegulationBatchImportState(phase: .fetchingCatalog), textKeys: keys
        )
        XCTAssertEqual(fetching.batchStatusKey, "road_regulation.batch.progress.fetching_catalog")
        XCTAssertNil(fetching.batchFailureErrorKey)

        let importing = RoadRegulationCatalogHeaderContent(
            status: .notChecked,
            batchImport: RoadRegulationBatchImportState(
                phase: .importing(
                    prefecture: tokyo,
                    detail: .downloading(RoadRegulationTransferProgress(receivedBytes: 10, expectedBytes: 100))
                )
            ),
            textKeys: keys
        )
        XCTAssertEqual(importing.batchStatusKey, "road_regulation.phase.downloading")

        let cancelling = RoadRegulationCatalogHeaderContent(
            status: .notChecked, batchImport: RoadRegulationBatchImportState(phase: .cancelling), textKeys: keys
        )
        XCTAssertEqual(cancelling.batchStatusKey, "road_regulation.batch.progress.cancelling")

        let catalogFailure = RoadRegulationBatchImportState(
            phase: .partiallyFailed(failedPrefecture: nil, error: .catalogUnavailable),
            targetPrefectures: [tokyo], completedPrefectures: [], remainingPrefectures: [tokyo]
        )
        let catalogFailedContent = RoadRegulationCatalogHeaderContent(status: .notChecked, batchImport: catalogFailure, textKeys: keys)
        XCTAssertEqual(catalogFailedContent.batchStatusKey, "road_regulation.batch.failure.catalog_title")
        XCTAssertEqual(catalogFailedContent.batchFailureErrorKey, "road_regulation.error.catalog_unavailable")
        XCTAssertEqual(catalogFailedContent.batchRetryActionKey, "road_regulation.batch.failure.retry_all")
        XCTAssertNil(catalogFailedContent.batchPartialKeptNoticeKey)

        let partialFailure = RoadRegulationBatchImportState(
            phase: .partiallyFailed(failedPrefecture: osaka, error: .downloadFailed),
            targetPrefectures: [tokyo, osaka], completedPrefectures: [tokyo], remainingPrefectures: [osaka]
        )
        let partialFailedContent = RoadRegulationCatalogHeaderContent(status: .notChecked, batchImport: partialFailure, textKeys: keys)
        XCTAssertEqual(partialFailedContent.batchStatusKey, "road_regulation.batch.failure.prefecture_title")
        XCTAssertEqual(partialFailedContent.batchFailureErrorKey, "road_regulation.error.download_failed")
        XCTAssertEqual(partialFailedContent.batchRetryActionKey, "road_regulation.batch.failure.retry_remaining")
        XCTAssertEqual(partialFailedContent.batchPartialKeptNoticeKey, "road_regulation.batch.failure.partial_kept")

        let completed = RoadRegulationCatalogHeaderContent(
            status: .notChecked, batchImport: RoadRegulationBatchImportState(phase: .completed(completedCount: 2)), textKeys: keys
        )
        XCTAssertEqual(completed.batchStatusKey, "road_regulation.batch.completed.title")
        XCTAssertNil(completed.batchFailureErrorKey)
        XCTAssertNil(completed.batchRetryActionKey)
        XCTAssertNil(completed.batchPartialKeptNoticeKey)
    }

    /// `init(state:)` は設定画面全体の状態から要更新数・単県取り込み中・一括取り込み状態を反映します。
    ///
    /// 責務: `RoadRegulationSettingsState` からの組み立て経路を検証します。
    func testInitFromSettingsStateReflectsUpdatableSingleImportAndBatchState() {
        let tokyo = RoadRegulationTestValues.prefecture(13)
        let okinawa = RoadRegulationTestValues.prefecture(47)
        let staleTokyo = RoadRegulationTestValues.dataset(tokyo, month: RoadRegulationTestValues.month(2026, 8), stamp: "202610010000")
        let catalog = RoadRegulationTestValues.catalog([tokyo, okinawa])

        var state = RoadRegulationSettingsState.initial(datasets: [staleTokyo])
        state.setCatalogStatus(.checked(at: RoadRegulationTestValues.fixedNow, catalog: catalog))

        let readyContent = RoadRegulationCatalogHeaderContent(state: state)
        XCTAssertEqual(readyContent.updatableCount, 1)
        XCTAssertTrue(readyContent.showsBatchUpdate)
        XCTAssertTrue(readyContent.canBatchUpdate)
        XCTAssertEqual(readyContent.statusKey, "road_regulation.data.checked")

        XCTAssertTrue(state.beginImport(of: okinawa))
        let singleImportingContent = RoadRegulationCatalogHeaderContent(state: state)
        XCTAssertTrue(singleImportingContent.showsBatchUpdate)
        XCTAssertFalse(singleImportingContent.canBatchUpdate)

        state.cancelImport()
        _ = state.beginBatchImport(prefectures: [tokyo])
        let batchContent = RoadRegulationCatalogHeaderContent(state: state)
        XCTAssertFalse(batchContent.canCheck)
        XCTAssertFalse(batchContent.showsBatchUpdate)
        XCTAssertFalse(batchContent.canBatchUpdate)
        XCTAssertEqual(batchContent.batchImport, state.batchImport)
        XCTAssertEqual(batchContent.batchStatusKey, "road_regulation.phase.preparing")
    }
}
