#if os(macOS)
import SwiftUI

/// 整備記録の入力ペインです。共通欄、明細、写真、オーバーホールの段階、ネジ記録を縦に並べます。
struct MacOSMaintenanceEditorView: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 部品・項目の定義です。
    let catalog: MaintenanceCatalog
    /// 保存中かを示します。
    let isSaving: Bool
    /// 直近の保存失敗などを説明するキーです。
    let failureKey: String?
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 傷の記録に結べる修理の整備記録です。
    let repairRecords: [MaintenanceRecord]
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// ツールバーと、スクロールする入力欄を並べます。
    ///
    /// 責務: 入力の区画の配置と、入力の問題の表示だけを行います。
    var body: some View {
        let issues = MaintenanceDraftValidator.issues(for: draft)
        VStack(spacing: 0) {
            toolbar(canSave: issues.isEmpty)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: metrics.editorSpacing) {
                    sections
                    MacOSMaintenanceEditorIssuesSection(issues: issues, failureKey: failureKey)
                }
                .padding(metrics.editorPadding)
                .frame(maxWidth: metrics.editorMaxWidth, alignment: .leading)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// 通常の記録の区画か、傷の記録の区画です。
    @ViewBuilder
    private var sections: some View {
        if draft.isDamageReport {
            MacOSMaintenanceEditorDamageSections(
                draft: draft,
                repairRecords: repairRecords,
                catalog: catalog,
                send: send,
                metrics: metrics
            )
        } else {
            MacOSMaintenanceEditorCommonSection(draft: draft, send: send, metrics: metrics)
            MacOSMaintenanceEditorWorkItemsSection(draft: draft, catalog: catalog, send: send, metrics: metrics)
            MacOSMaintenanceEditorPhotosSection(draft: draft, send: send, metrics: metrics)
            if draft.hasOverhaulWork {
                MacOSMaintenanceEditorOverhaulStageSection(draft: draft, send: send, metrics: metrics)
            }
            if draft.hasHeavyWork {
                MacOSMaintenanceEditorFastenersSection(draft: draft, send: send, metrics: metrics)
            }
        }
    }

    /// 見出しと、削除・取り消し・保存の操作です。
    private func toolbar(canSave: Bool) -> some View {
        HStack {
            Text("sidebar.maintenance").font(.system(size: metrics.editorTitleFontSize, weight: .bold, design: .rounded))
            Spacer()
            if let recordID = draft.recordID {
                Button(role: .destructive) { send(.deleteRequested(recordID)) } label: { Image(systemName: "trash") }
                    .help("maintenance.delete")
            }
            Button("maintenance.cancel") { send(.editingCancelled) }
            Button("maintenance.save") { send(.saveRequested) }
                .buttonStyle(.borderedProminent)
                .disabled(!canSave || isSaving)
        }
        .padding(.horizontal, metrics.editorPadding)
        .frame(height: metrics.toolbarHeight)
    }
}
#endif
