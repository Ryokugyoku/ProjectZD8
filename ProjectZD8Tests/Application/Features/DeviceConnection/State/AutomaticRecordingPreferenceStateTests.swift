import XCTest
@testable import ProjectZD8

/// 自動記録設定の表示状態 `AutomaticRecordingPreferenceState` の計算プロパティを検証します。
@MainActor
final class AutomaticRecordingPreferenceStateTests: XCTestCase {
    /// 既定の状態では未サインイン・プライマリー未設定・選択画面非表示で、「通知から開始」が選択中です。
    ///
    /// 責務: 既定値(未サインイン・`hasPrimaryAdapter == false`・未表示・オフ)での状態と計算プロパティを確認します。
    func testDefaultStateIsSignedOutWithoutPrimaryAdapterAndStartFromNotification() {
        let state = AutomaticRecordingPreferenceState()
        XCTAssertFalse(state.isSignedIn)
        XCTAssertFalse(state.hasPrimaryAdapter)
        XCTAssertFalse(state.isChoicePromptCompleted)
        XCTAssertFalse(state.isAutomaticRecordingEnabled)
        XCTAssertFalse(state.isChoicePromptPresented)
        XCTAssertEqual(state.settingsSection.selectedChoice, .startFromNotification)
    }

    /// 設定区画の選択中は保存値に従い、サインインやプライマリーアダプター等の表示条件には干渉されません。
    ///
    /// 責務: `settingsSection` がオン・オフの両方で保存値どおりの選択肢を返し、他フラグ変化で変わらないことを確認します。
    func testSettingsSectionFollowsSavedPreferenceWithoutPromptFlagInterference() {
        var state = AutomaticRecordingPreferenceState()
        state.isAutomaticRecordingEnabled = true
        state.isSignedIn = true
        state.hasPrimaryAdapter = true
        state.isChoicePromptCompleted = true
        XCTAssertEqual(state.settingsSection.selectedChoice, .startAutomatically)

        state.hasPrimaryAdapter = false
        state.isSignedIn = false
        state.isChoicePromptCompleted = false
        XCTAssertEqual(state.settingsSection.selectedChoice, .startAutomatically)

        state.isAutomaticRecordingEnabled = false
        state.hasPrimaryAdapter = true
        XCTAssertEqual(state.settingsSection.selectedChoice, .startFromNotification)
    }

    /// 選択画面はサインイン済み・プライマリーアダプター設定済み・未表示の時だけ表示します。
    ///
    /// 責務: `isChoicePromptPresented` をサインイン状態・プライマリー設定有無・表示済みフラグの全8通りで確認します。
    func testChoicePromptPresentedOnlyWhenSignedInWithPrimaryAdapterAndNotCompleted() {
        let cases: [(isSignedIn: Bool, hasPrimaryAdapter: Bool, isCompleted: Bool, expected: Bool)] = [
            (false, false, false, false),
            (false, false, true, false),
            (false, true, false, false),
            (false, true, true, false),
            (true, false, false, false),
            (true, false, true, false),
            (true, true, false, true),
            (true, true, true, false)
        ]
        for item in cases {
            var state = AutomaticRecordingPreferenceState()
            state.isSignedIn = item.isSignedIn
            state.hasPrimaryAdapter = item.hasPrimaryAdapter
            state.isChoicePromptCompleted = item.isCompleted
            XCTAssertEqual(
                state.isChoicePromptPresented,
                item.expected,
                "signedIn=\(item.isSignedIn) hasPrimary=\(item.hasPrimaryAdapter) completed=\(item.isCompleted)"
            )
        }
    }
}
