import XCTest
@testable import ProjectZD8

/// `AccountDeletionNavigationPolicy` が削除段階に応じて遷移・シート閉鎖可否を判定する規則を検証します。
final class AccountDeletionNavigationPolicyTests: XCTestCase {
    /// 削除フロー進行中の非 `.idle` 全 4 段階です。
    private let nonIdlePhases: [AccountDeletionPhase] = [
        .warning,
        .reviewing,
        .deleting,
        .failed
    ]

    /// 画面遷移許可は `.idle` のみ `true`、非 `.idle` の 4 段階はすべて `false` であることを検証します。
    ///
    /// 責務: 削除フロー進行中にサイドバー・タブ・ショートカット等による遷移を確実に抑止できることを保証します。
    func testAllowsDestinationChangeOnlyWhenIdle() {
        XCTAssertTrue(AccountDeletionNavigationPolicy.allowsDestinationChange(for: .idle))

        for phase in nonIdlePhases {
            XCTAssertFalse(
                AccountDeletionNavigationPolicy.allowsDestinationChange(for: phase),
                "\(phase) 中は画面遷移を許可してはいけません"
            )
        }
    }

    /// 設定シート閉鎖許可は `.idle` のみ `true`、非 `.idle` の 4 段階はすべて `false` であることを検証します。
    ///
    /// 責務: 設定シート上の削除進行・失敗表示がスワイプ閉鎖や他シート排他で失われないことを保証します。
    func testAllowsSettingsDismissOnlyWhenIdle() {
        XCTAssertTrue(AccountDeletionNavigationPolicy.allowsSettingsDismiss(for: .idle))

        for phase in nonIdlePhases {
            XCTAssertFalse(
                AccountDeletionNavigationPolicy.allowsSettingsDismiss(for: phase),
                "\(phase) 中は設定シート閉鎖を許可してはいけません"
            )
        }
    }

    /// 確認シート閉鎖許可は `.deleting` のみ `false`、それ以外の全 4 段階は `true` であることを検証します。
    ///
    /// 責務: 削除実行中のみキャンセル・対話的閉鎖を抑止し、確認・警告・失敗段階ではユーザーが閉じられることを保証します。
    func testAllowsReviewSheetDismissBlocksOnlyDeleting() {
        XCTAssertFalse(AccountDeletionNavigationPolicy.allowsReviewSheetDismiss(for: .deleting))

        let dismissiblePhases: [AccountDeletionPhase] = [.idle, .warning, .reviewing, .failed]
        for phase in dismissiblePhases {
            XCTAssertTrue(
                AccountDeletionNavigationPolicy.allowsReviewSheetDismiss(for: phase),
                "\(phase) では確認シート閉鎖を許可する必要があります"
            )
        }
    }

    /// フローアクティブ判定は `.idle` が `false`、非 `.idle` の 4 段階がすべて `true` であることを検証します。
    ///
    /// 責務: 削除オーバーレイおよび操作ロックの有効判定が `.idle` との境界で厳密に切り替わることを保証します。
    func testIsFlowActiveOnlyWhenNotIdle() {
        XCTAssertFalse(AccountDeletionNavigationPolicy.isFlowActive(for: .idle))

        for phase in nonIdlePhases {
            XCTAssertTrue(
                AccountDeletionNavigationPolicy.isFlowActive(for: phase),
                "\(phase) はアクティブな削除フローとして扱う必要があります"
            )
        }
    }

    /// 全 5 段階に対する 4 つのポリシーメソッドの全組み合わせ不変条件を検証します。
    ///
    /// 責務: 各段階における遷移・設定閉鎖・確認閉鎖・アクティブ状態の組み合わせが仕様表と一致することを保証します。
    func testAllPhasesSatisfyCombinedPolicyTable() {
        let expectations: [(
            phase: AccountDeletionPhase,
            allowsDestination: Bool,
            allowsSettingsDismiss: Bool,
            allowsReviewDismiss: Bool,
            isActive: Bool
        )] = [
            (.idle, true, true, true, false),
            (.warning, false, false, true, true),
            (.reviewing, false, false, true, true),
            (.deleting, false, false, false, true),
            (.failed, false, false, true, true)
        ]

        for expected in expectations {
            XCTAssertEqual(
                AccountDeletionNavigationPolicy.allowsDestinationChange(for: expected.phase),
                expected.allowsDestination,
                "\(expected.phase) の allowsDestinationChange が不正です"
            )
            XCTAssertEqual(
                AccountDeletionNavigationPolicy.allowsSettingsDismiss(for: expected.phase),
                expected.allowsSettingsDismiss,
                "\(expected.phase) の allowsSettingsDismiss が不正です"
            )
            XCTAssertEqual(
                AccountDeletionNavigationPolicy.allowsReviewSheetDismiss(for: expected.phase),
                expected.allowsReviewDismiss,
                "\(expected.phase) の allowsReviewSheetDismiss が不正です"
            )
            XCTAssertEqual(
                AccountDeletionNavigationPolicy.isFlowActive(for: expected.phase),
                expected.isActive,
                "\(expected.phase) の isFlowActive が不正です"
            )
        }
    }
}
