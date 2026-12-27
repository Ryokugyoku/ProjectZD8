import Foundation

/// 車両プロフィール編集の未保存破棄確認に関する判定仕様と文言キーを定義します。
enum VehicleEditorDiscardConfirmation {
    /// 破棄確認アラートへ表示するローカライズキー一式です。
    struct AlertContent: Equatable, Sendable {
        /// 確認ダイアログのタイトルキーです。
        let titleKey: String
        /// 確認ダイアログの本文キーです。
        let messageKey: String
        /// 編集内容を破棄して閉じる操作のボタンキーです。
        let discardActionKey: String
        /// ダイアログを閉じて編集を継続する操作のボタンキーです。
        let keepEditingKey: String
    }

    /// 破棄確認アラート用の既定文言キー一式です。
    static let alertContent = AlertContent(
        titleKey: "garage.editor.discard.title",
        messageKey: "garage.editor.discard.message",
        discardActionKey: "garage.editor.discard.action",
        keepEditingKey: "garage.editor.discard.cancel"
    )

    /// キャンセル操作時に未保存変更の破棄確認アラートを表示すべきかを返します。
    ///
    /// 責務: 保存処理中でなく、かつ未保存変更が存在する場合のみ確認を要求します。
    /// - Parameters:
    ///   - hasUnsavedChanges: 編集ドラフトに未保存変更があるかどうか。
    ///   - isSaving: 保存処理が進行中かどうか。
    /// - Returns: 破棄確認を表示すべき場合は `true`。
    static func shouldConfirmDiscard(hasUnsavedChanges: Bool, isSaving: Bool) -> Bool {
        !isSaving && hasUnsavedChanges
    }

    /// 編集種別に応じた車両管理のキャンセル操作を返します。
    ///
    /// 責務: 新規登録時は `.registrationCancelled`、既存車両編集時は `.editCancelled` へ正規化します。
    /// - Parameter isRegistration: 新規登録フローかどうか。
    /// - Returns: 送出すべき `VehicleManagementAction`。
    static func cancelAction(isRegistration: Bool) -> VehicleManagementAction {
        isRegistration ? .registrationCancelled : .editCancelled
    }
}
