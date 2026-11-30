#if os(iOS)
import SwiftUI

/// iPhoneで整備記録を入力する画面です。保存・取り消し・削除の確認もここで受けます。
struct IOSMaintenanceEditorView: View {
    /// Maintenanceが提供する一覧と編集状態です。
    let state: MaintenanceState
    /// 画面操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 入力のフォームと、ツールバー・確認の alert を描画します。
    ///
    /// 責務: セクションの配置と、保存・取り消し・確認の接続だけを行います。
    var body: some View {
        NavigationStack {
            if let draft = state.draft {
                form(draft)
                    .navigationTitle("sidebar.maintenance")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { toolbar(draft) }
            }
        }
        .alert(
            Text(LocalizedStringKey(state.pendingConfirmation?.titleKey ?? "")),
            isPresented: confirmationPresented,
            presenting: state.pendingConfirmation
        ) { confirmation in
            Button(LocalizedStringKey(confirmation.actionKey), role: .destructive) { send(.confirmationAccepted) }
            Button(LocalizedStringKey(confirmation.dismissKey), role: .cancel) { send(.confirmationDismissed) }
        } message: { confirmation in
            Text(LocalizedStringKey(confirmation.messageKey))
        }
        .accessibilityIdentifier("ios-maintenance-editor")
    }

    /// 入力欄のセクションを並べたフォームです。
    ///
    /// 責務: 共通欄・明細・写真・オーバーホールの段階・ネジ記録(傷の記録では写真・図・種類・状態・詳細)・問題・削除を順に並べます。
    /// - Parameter draft: 入力中の記録。
    /// - Returns: フォーム。
    private func form(_ draft: MaintenanceEditorDraft) -> some View {
        let editing = IOSMaintenanceDraftEditing(draft: draft, send: send)
        let issues = MaintenanceDraftValidator.issues(for: draft)
        return Form {
            if draft.isDamageReport {
                IOSMaintenanceEditorDamageSections(editing: editing, repairRecords: repairRecords(draft), catalog: state.catalog)
            } else {
                IOSMaintenanceEditorCommonSection(editing: editing)
                IOSMaintenanceEditorWorkItemsSection(editing: editing, catalog: state.catalog, issues: issues)
                IOSMaintenanceEditorPhotoSection(editing: editing)
                if draft.hasOverhaulWork {
                    IOSMaintenanceEditorOverhaulStageSection(editing: editing)
                }
                if draft.hasHeavyWork {
                    IOSMaintenanceEditorFastenerSection(editing: editing)
                }
            }
            IOSMaintenanceEditorIssuesSection(issues: issues, failureKey: state.failureKey)
            if let recordID = draft.recordID {
                Section {
                    Button("maintenance.delete", role: .destructive) { send(.deleteRequested(recordID)) }
                }
            }
        }
    }

    /// 傷の記録に結べる修理の整備記録です。
    ///
    /// 責務: 同じ車両の損傷でない記録を、編集中の記録を除いて返します。
    /// - Parameter draft: 入力中の記録。
    /// - Returns: 候補の記録。
    private func repairRecords(_ draft: MaintenanceEditorDraft) -> [MaintenanceRecord] {
        MaintenanceDamageRepairCandidates.records(records: state.records, vehicleID: draft.vehicleID, excluding: draft.recordID)
    }

    /// 取り消しと保存のツールバーです。保存は入力の問題がない時だけ押せます。
    ///
    /// 責務: 取り消しと保存の操作を Action へ結びます。
    /// - Parameter draft: 入力中の記録。
    /// - Returns: ツールバーの中身。
    @ToolbarContentBuilder
    private func toolbar(_ draft: MaintenanceEditorDraft) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("maintenance.cancel") { send(.editingCancelled) }
        }
        ToolbarItem(placement: .confirmationAction) {
            Button("maintenance.save") { send(.saveRequested) }
                .disabled(!MaintenanceDraftValidator.issues(for: draft).isEmpty || state.phase == .saving)
        }
    }

    /// 確認待ちの操作がある間だけ確認を表示する Binding です。
    private var confirmationPresented: Binding<Bool> {
        Binding(
            get: { state.pendingConfirmation != nil },
            set: { if !$0 { send(.confirmationDismissed) } }
        )
    }
}
#endif
