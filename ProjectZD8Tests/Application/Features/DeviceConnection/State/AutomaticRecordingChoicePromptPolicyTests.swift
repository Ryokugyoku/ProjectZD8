import XCTest
@testable import ProjectZD8

/// 初回の選択画面の表示条件 `AutomaticRecordingChoicePromptPolicy` を検証します。
@MainActor
final class AutomaticRecordingChoicePromptPolicyTests: XCTestCase {
    /// サインイン済み・非デモのプライマリーアダプター設定済み・未表示の端末では表示します。
    ///
    /// 責務: 表示条件が真になる唯一の組合せを確認します。
    func testPresentsWhenSignedInWithPrimaryAdapterAndNotCompleted() {
        XCTAssertTrue(
            AutomaticRecordingChoicePromptPolicy.shouldPresent(
                isSignedIn: true,
                hasPrimaryAdapter: true,
                isPromptCompleted: false
            )
        )
    }

    /// サインイン済みかつ未表示でもプライマリーアダプター未設定なら表示しません。
    ///
    /// 責務: プライマリーアダプター未設定またはデモのみ設定時に偽になることを確認します。
    func testDoesNotPresentWithoutPrimaryAdapter() {
        XCTAssertFalse(
            AutomaticRecordingChoicePromptPolicy.shouldPresent(
                isSignedIn: true,
                hasPrimaryAdapter: false,
                isPromptCompleted: false
            )
        )
    }

    /// 3引数の全8通りでサインイン済み・非デモプライマリー設定済み・未表示の時だけ真になることを検証します。
    ///
    /// 責務: `isSignedIn`・`hasPrimaryAdapter`・`isPromptCompleted` の全8通りの真理値表を漏れなく確認します。
    func testShouldPresentMatchesTruthTableForAllEightCombinations() {
        let cases: [(isSignedIn: Bool, hasPrimaryAdapter: Bool, isPromptCompleted: Bool, expected: Bool)] = [
            (false, false, false, false),
            (false, false, true, false),
            (false, true, false, false),
            (false, true, true, false),
            (true, false, false, false),
            (true, false, true, false),
            (true, true, false, true),
            (true, true, true, false)
        ]
        let uniqueKeys = Set(cases.map { "\($0.isSignedIn)-\($0.hasPrimaryAdapter)-\($0.isPromptCompleted)" })
        XCTAssertEqual(uniqueKeys.count, 8)
        for item in cases {
            let actual = AutomaticRecordingChoicePromptPolicy.shouldPresent(
                isSignedIn: item.isSignedIn,
                hasPrimaryAdapter: item.hasPrimaryAdapter,
                isPromptCompleted: item.isPromptCompleted
            )
            XCTAssertEqual(
                actual,
                item.expected,
                "signedIn=\(item.isSignedIn) hasPrimary=\(item.hasPrimaryAdapter) completed=\(item.isPromptCompleted)"
            )
        }
    }
}
