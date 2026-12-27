import XCTest
@testable import ProjectZD8

/// `VehicleEditorDiscardConfirmation` の破棄確認条件・キャンセル種別変換・アラートキー定義を検証します。
@MainActor
final class VehicleEditorDiscardConfirmationTests: XCTestCase {
    /// 破棄確認アラートの既定ローカライズキー一式が期待通り定義され、重複しないことを検証します。
    ///
    /// 責務: コンテキスト固有の `garage.editor.discard.*` 4 キーが欠落・取り違えなく定義されていることを確認します。
    func testAlertContentDefinesExpectedLocalizationKeys() {
        let content = VehicleEditorDiscardConfirmation.alertContent
        XCTAssertEqual(content.titleKey, "garage.editor.discard.title")
        XCTAssertEqual(content.messageKey, "garage.editor.discard.message")
        XCTAssertEqual(content.discardActionKey, "garage.editor.discard.action")
        XCTAssertEqual(content.keepEditingKey, "garage.editor.discard.cancel")

        let keys = [content.titleKey, content.messageKey, content.discardActionKey, content.keepEditingKey]
        XCTAssertEqual(Set(keys).count, 4)
    }

    /// `shouldConfirmDiscard(hasUnsavedChanges:isSaving:)` の全 4 組合せを検証します。
    ///
    /// 責務: 保存中でなく、かつ未保存変更が存在する場合のみ `true` を返す境界条件を確認します。
    func testShouldConfirmDiscardCoversAllCombinations() {
        XCTAssertFalse(VehicleEditorDiscardConfirmation.shouldConfirmDiscard(hasUnsavedChanges: false, isSaving: false))
        XCTAssertFalse(VehicleEditorDiscardConfirmation.shouldConfirmDiscard(hasUnsavedChanges: false, isSaving: true))
        XCTAssertTrue(VehicleEditorDiscardConfirmation.shouldConfirmDiscard(hasUnsavedChanges: true, isSaving: false))
        XCTAssertFalse(VehicleEditorDiscardConfirmation.shouldConfirmDiscard(hasUnsavedChanges: true, isSaving: true))
    }

    /// `cancelAction(isRegistration:)` が登録・編集それぞれの適切な `VehicleManagementAction` を返すことを検証します。
    ///
    /// 責務: 新規登録時は `.registrationCancelled`、既存車両編集時は `.editCancelled` へ正規化されることを確認します。
    func testCancelActionMapsRegistrationAndEdit() {
        let registrationAction = VehicleEditorDiscardConfirmation.cancelAction(isRegistration: true)
        if case .registrationCancelled = registrationAction {
            // 期待通り
        } else {
            XCTFail("新規登録キャンセルが .registrationCancelled ではありません: \(registrationAction)")
        }

        let editAction = VehicleEditorDiscardConfirmation.cancelAction(isRegistration: false)
        if case .editCancelled = editAction {
            // 期待通り
        } else {
            XCTFail("既存車両編集キャンセルが .editCancelled ではありません: \(editAction)")
        }
    }
}
