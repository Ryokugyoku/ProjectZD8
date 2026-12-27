#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone で整備記録を入力する画面です。保存・取り消し・削除の確認もここで受けます。
struct IOSMaintenanceEditorView: View {
    /// Maintenance が提供する一覧と編集状態です。
    let state: MaintenanceState
    /// 画面操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 入力のフォームと、ツールバー・確認の alert を描画します。
    ///
    /// 責務: `editingSessionID` ごとのフォーム初期化、インラインエラー表示、保存・取り消し・確認を接続します。
    var body: some View {
        NavigationStack {
            if let draft = state.draft {
                form(draft)
                    .id(state.editingSessionID)
                    .navigationTitle(LocalizedStringKey(MaintenancePresentationContent.editorTitleKey(for: draft)))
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

    /// 入力欄のセクションを並べた `.grouped` フォームです。
    ///
    /// 責務: 先頭エラーバナー・共通欄・明細・写真・オーバーホール・締結・検証問題・削除を並べます。
    private func form(_ draft: MaintenanceEditorDraft) -> some View {
        let editing = IOSMaintenanceDraftEditing(draft: draft, send: send)
        let issues = MaintenanceDraftValidator.issues(for: draft)
        return Form {
            if let failureKey = state.editorFailureKey {
                failureBannerSection(key: failureKey)
            }
            if draft.isDamageReport {
                IOSMaintenanceEditorDamageSections(
                    editing: editing,
                    photoRevision: state.photoRevision,
                    repairRecords: repairRecords(draft),
                    catalog: state.catalog
                )
            } else {
                IOSMaintenanceEditorCommonSection(editing: editing)
                IOSMaintenanceEditorWorkItemsSection(editing: editing, catalog: state.catalog, issues: issues)
                IOSMaintenanceEditorPhotoSection(editing: editing, photoRevision: state.photoRevision)
                if draft.hasOverhaulWork {
                    IOSMaintenanceEditorOverhaulStageSection(editing: editing)
                }
                if draft.hasHeavyWork {
                    IOSMaintenanceEditorFastenerSection(editing: editing)
                }
            }
            IOSMaintenanceEditorIssuesSection(issues: issues, failureKey: nil)
            if let recordID = draft.recordID {
                Section {
                    Button("maintenance.delete", role: .destructive) { send(.deleteRequested(recordID)) }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDismissesKeyboard(.interactively)
        .iosKeyboardDoneToolbar()
    }

    /// 保存・削除・写真取込失敗時にエディタ先頭へ表示するインラインエラーバナーセクションです。
    private func failureBannerSection(key: String) -> some View {
        Section {
            HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignColorTokens.destructiveRed)
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(key))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.destructiveRed)
                    Text("maintenance.editor.retry_hint")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                Button {
                    send(.editorFailureDismissed)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("maintenance.close"))
            }
            .padding(.vertical, DesignSpacingTokens.xs)
        }
    }

    /// 傷の記録に結べる修理の整備記録です。
    private func repairRecords(_ draft: MaintenanceEditorDraft) -> [MaintenanceRecord] {
        MaintenanceDamageRepairCandidates.records(records: state.records, vehicleID: draft.vehicleID, excluding: draft.recordID)
    }

    /// 取り消しと保存のツールバーです。保存は入力の問題がない時だけ押せます。
    @ToolbarContentBuilder
    private func toolbar(_ draft: MaintenanceEditorDraft) -> some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("maintenance.cancel") { send(.editingCancelled) }
                .disabled(state.phase == .saving)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button {
                send(.saveRequested)
            } label: {
                if state.phase == .saving {
                    ProgressView()
                } else {
                    Text("maintenance.save")
                }
            }
            .tint(DesignColorTokens.accentCyan)
            .disabled(!MaintenancePresentationContent.canSave(draft: draft, phase: state.phase))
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
