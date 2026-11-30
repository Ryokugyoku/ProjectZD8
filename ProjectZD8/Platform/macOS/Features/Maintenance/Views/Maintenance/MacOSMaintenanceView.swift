#if os(macOS)
import SwiftUI

/// macOSで車両別の整備記録を一覧し、入力します。
struct MacOSMaintenanceView: View {
    /// Maintenanceが提供する一覧と編集状態です。
    let state: MaintenanceState
    /// 画面操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 現在のウインドウに対応するAppShell寸法です。
    let metrics: MacOSAppShellMetrics

    /// 記録の始め方シートを表示するかを示します。
    @State private var showsEntrySheet = false

    /// 左の一覧と右の入力(または案内)を並べる2列画面です。
    ///
    /// 責務: 部品の配置、確認alert、記録の始め方・部品別履歴のsheetの接続だけを行います。
    var body: some View {
        HStack(spacing: 0) {
            MacOSMaintenanceSidebar(state: state, send: send, metrics: maintenanceMetrics) { showsEntrySheet = true }
                .frame(
                    minWidth: maintenanceMetrics.sidebarMinWidth,
                    idealWidth: maintenanceMetrics.sidebarIdealWidth,
                    maxWidth: maintenanceMetrics.sidebarMaxWidth
                )
            Divider()
            detail
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("macos-maintenance")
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
        .sheet(isPresented: $showsEntrySheet) {
            MacOSMaintenanceEntrySheet(state: state, send: send, metrics: maintenanceMetrics)
        }
        .sheet(isPresented: historyPresented) { historySheet }
    }

    /// 画面専用の寸法です。
    private var maintenanceMetrics: MacOSMaintenanceMetrics {
        MacOSMaintenanceMetrics(scale: metrics.scale)
    }

    /// 入力中なら入力、そうでなければ案内を出す右ペインです。
    @ViewBuilder
    private var detail: some View {
        if let draft = state.draft {
            MacOSMaintenanceEditorView(
                draft: draft,
                catalog: state.catalog,
                isSaving: state.phase == .saving,
                failureKey: state.failureKey,
                send: send,
                repairRecords: MaintenanceDamageRepairCandidates.records(
                    records: state.records,
                    vehicleID: draft.vehicleID,
                    excluding: draft.recordID
                ),
                metrics: maintenanceMetrics
            )
        } else {
            MacOSMaintenanceOverview(lastSynchronizedAt: state.lastSynchronizedAt, metrics: maintenanceMetrics)
        }
    }

    /// 部品別履歴のsheetの中身です。
    @ViewBuilder
    private var historySheet: some View {
        if let partID = state.historyPartID {
            MacOSMaintenancePartHistoryView(
                partID: partID,
                entries: state.partHistory,
                catalog: state.catalog,
                metrics: maintenanceMetrics
            ) { send(.partHistoryRequested(nil)) }
        }
    }

    /// 確認待ちの操作がある間だけ確認を表示するBindingです。
    private var confirmationPresented: Binding<Bool> {
        Binding(
            get: { state.pendingConfirmation != nil },
            set: { if !$0 { send(.confirmationDismissed) } }
        )
    }

    /// 部品別履歴の表示対象がある間だけsheetを表示するBindingです。
    private var historyPresented: Binding<Bool> {
        Binding(
            get: { state.historyPartID != nil },
            set: { if !$0 { send(.partHistoryRequested(nil)) } }
        )
    }
}
#endif
