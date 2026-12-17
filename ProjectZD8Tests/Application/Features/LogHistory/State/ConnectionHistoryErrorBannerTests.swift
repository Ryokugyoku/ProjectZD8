import Foundation
import XCTest
@testable import ProjectZD8

/// 接続履歴画面の非破壊エラーバナー導出ロジックを検証します。
@MainActor
final class ConnectionHistoryErrorBannerTests: XCTestCase {
    /// 同期成功・待機中・進行中で他エラーがない場合はバナーを返しません。
    ///
    /// 責務: 正常時の各 `syncPhase` でエラーバナーが空配列であることを確認します。
    func testNoFailuresProduceEmptyBanners() {
        for phase in [ConnectionHistorySyncPhase.idle, .syncing, .synchronized] {
            let state = ConnectionHistoryState(syncPhase: phase)
            XCTAssertTrue(ConnectionHistoryErrorBanner.banners(in: state).isEmpty, "\(phase)")
        }
    }

    /// 各エラー状態が単独で発生したときの種別・文言キー・アクションを検証します。
    ///
    /// 責務: 同期失敗・Raw削除失敗・自動退避失敗それぞれのバナー属性が仕様どおり導出されることを確認します。
    func testIndividualErrorBannersMatchExpectedAttributes() {
        let syncFailedState = ConnectionHistoryState(syncPhase: .failed)
        XCTAssertEqual(
            ConnectionHistoryErrorBanner.banners(in: syncFailedState),
            [
                ConnectionHistoryErrorBanner(
                    id: .syncFailed,
                    kind: .warning,
                    messageKey: "history.sync.failed.message",
                    actionButton: .init(titleKey: "history.error.retry", action: .refreshRequested),
                    dismissAction: .syncFailureDismissed
                )
            ]
        )

        let rawRemovalState = ConnectionHistoryState(rawRemovalFailureKey: "history.error.local_removal")
        XCTAssertEqual(
            ConnectionHistoryErrorBanner.banners(in: rawRemovalState),
            [
                ConnectionHistoryErrorBanner(
                    id: .rawRemovalFailed,
                    kind: .error,
                    messageKey: "history.error.local_removal",
                    actionButton: .init(titleKey: "history.error.dismiss", action: .rawRemovalFailureDismissed),
                    dismissAction: .rawRemovalFailureDismissed
                )
            ]
        )

        let rawEvictionState = ConnectionHistoryState(rawEvictionFailureKey: "history.error.raw_eviction")
        XCTAssertEqual(
            ConnectionHistoryErrorBanner.banners(in: rawEvictionState),
            [
                ConnectionHistoryErrorBanner(
                    id: .rawEvictionFailed,
                    kind: .warning,
                    messageKey: "history.error.raw_eviction",
                    actionButton: .init(titleKey: "history.error.dismiss", action: .rawEvictionFailureDismissed),
                    dismissAction: .rawEvictionFailureDismissed
                )
            ]
        )
    }

    /// 3種類のエラーが同時に発生したときは優先順（同期失敗 → Raw削除失敗 → 自動退避失敗）で重複なく並びます。
    ///
    /// 責務: 複数エラー重複発生時の優先順位と一意性を確認します。
    func testMultipleFailuresProduceOrderedUniqueBanners() {
        let state = ConnectionHistoryState(
            rawRemovalFailureKey: "history.error.local_removal",
            rawEvictionFailureKey: "history.error.raw_eviction",
            syncPhase: .failed
        )

        let banners = ConnectionHistoryErrorBanner.banners(in: state)

        XCTAssertEqual(banners.map(\.id), [.syncFailed, .rawRemovalFailed, .rawEvictionFailed])
        XCTAssertEqual(Set(banners.map(\.id)).count, 3)
    }
}
