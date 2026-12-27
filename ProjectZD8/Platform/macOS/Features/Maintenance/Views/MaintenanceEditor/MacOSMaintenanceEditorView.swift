#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS のシート内で整備記録を編集する画面です。未保存変更・削除確認アラートもシート側で受けます。
struct MacOSMaintenanceEditorView: View {
    /// 整備機能の現在状態です。
    let state: MaintenanceState
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// ヘッダー、インラインエラー、入力セクション、シート側排他アラートを描画します。
    ///
    /// 責務: 編集セッション ID ごとにフォームを管理し、シート上での保存・破棄・削除確認を完結させます。
    var body: some View {
        Group {
            if let draft = state.draft {
                editorContent(draft: draft)
                    .id(state.editingSessionID)
            }
        }
        .background(DesignColorTokens.backgroundGrouped)
        .frame(
            minWidth: MacOSMaintenanceMetrics.editorSheetMinWidth,
            idealWidth: MacOSMaintenanceMetrics.editorSheetIdealWidth,
            maxWidth: MacOSMaintenanceMetrics.editorSheetMaxWidth,
            minHeight: MacOSMaintenanceMetrics.editorSheetMinHeight,
            idealHeight: MacOSMaintenanceMetrics.editorSheetIdealHeight,
            maxHeight: MacOSMaintenanceMetrics.editorSheetMaxHeight
        )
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
        .accessibilityIdentifier("macos-maintenance-editor")
    }

    /// ツールバーヘッダーとスクロールする入力セクション群です。
    private func editorContent(draft: MaintenanceEditorDraft) -> some View {
        let issues = MaintenanceDraftValidator.issues(for: draft)
        let isSaving = state.phase == .saving
        let canSave = MaintenancePresentationContent.canSave(draft: draft, phase: state.phase)
        return VStack(spacing: 0) {
            editorHeader(draft: draft, canSave: canSave, isSaving: isSaving)
            Rectangle().fill(DesignColorTokens.separator).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacingTokens.lg) {
                    if let failureKey = state.editorFailureKey {
                        failureBanner(key: failureKey)
                    }
                    sections(draft: draft)
                    MacOSMaintenanceEditorIssuesSection(issues: issues)
                }
                .padding(DesignSpacingTokens.xl)
                .frame(maxWidth: MacOSMaintenanceMetrics.detailMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .top)
            }
        }
    }

    /// シート上部のタイトル・削除・キャンセル・保存ヘッダーです。
    private func editorHeader(
        draft: MaintenanceEditorDraft,
        canSave: Bool,
        isSaving: Bool
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(MaintenancePresentationContent.editorTitleKey(for: draft)))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                if let vehicle = state.vehicles.first(where: { $0.id == draft.vehicleID }),
                   let vehicleName = MaintenancePresentationContent.displayVehicleName(for: vehicle) {
                    Text(vehicleName)
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            Spacer(minLength: DesignSpacingTokens.md)
            if let recordID = draft.recordID {
                Button(role: .destructive) { send(.deleteRequested(recordID)) } label: {
                    Image(systemName: "trash")
                }
                .disabled(isSaving)
                .help("maintenance.delete")
            }
            Button("maintenance.cancel") { send(.editingCancelled) }
                .disabled(isSaving)
            Button {
                send(.saveRequested)
            } label: {
                if isSaving {
                    ProgressView().controlSize(.small)
                } else {
                    Text("maintenance.save")
                }
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!canSave)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.vertical, DesignSpacingTokens.md)
        .background(DesignColorTokens.backgroundPrimary)
    }

    /// 保存・削除・写真取込失敗時にエディタ上部へ表示するインラインエラーバナーです。
    private func failureBanner(key: String) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.md)
        return HStack(alignment: .top, spacing: DesignSpacingTokens.sm) {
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
            .help("maintenance.close")
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(DesignColorTokens.destructiveRed.opacity(0.10), in: shape)
        .overlay {
            shape.strokeBorder(DesignColorTokens.destructiveRed.opacity(0.35), lineWidth: 1)
        }
    }

    /// 通常の記録の区画か、傷の記録の区画です。
    @ViewBuilder
    private func sections(draft: MaintenanceEditorDraft) -> some View {
        let repairRecords = MaintenanceDamageRepairCandidates.records(
            records: state.records,
            vehicleID: draft.vehicleID,
            excluding: draft.recordID
        )
        if draft.isDamageReport {
            MacOSMaintenanceEditorDamageSections(
                draft: draft,
                photoRevision: state.photoRevision,
                repairRecords: repairRecords,
                catalog: state.catalog,
                send: send
            )
        } else {
            MacOSMaintenanceEditorCommonSection(draft: draft, send: send)
            MacOSMaintenanceEditorWorkItemsSection(draft: draft, catalog: state.catalog, send: send)
            MacOSMaintenanceEditorPhotosSection(draft: draft, photoRevision: state.photoRevision, send: send)
            if draft.hasOverhaulWork {
                MacOSMaintenanceEditorOverhaulStageSection(draft: draft, send: send)
            }
            if draft.hasHeavyWork {
                MacOSMaintenanceEditorFastenersSection(draft: draft, send: send)
            }
        }
    }

    /// 確認待ちの操作がある間だけシート内でアラートを表示する Binding です。
    private var confirmationPresented: Binding<Bool> {
        Binding(
            get: { state.draft != nil && state.pendingConfirmation != nil },
            set: { if !$0 { send(.confirmationDismissed) } }
        )
    }
}
#endif
