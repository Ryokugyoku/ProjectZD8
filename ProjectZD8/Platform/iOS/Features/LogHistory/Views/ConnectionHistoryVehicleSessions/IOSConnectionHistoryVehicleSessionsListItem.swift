#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1件のセッション行へ詳細導線、複数選択切替、必要なアップロード、端末容量解放操作を縦に並べた一覧項目です。
struct IOSConnectionHistoryVehicleSessionsListItem: View {
    /// 表示する終了済みセッションです。
    let session: ConnectionSession
    /// 複数選択モードが有効かどうかを示します。
    var isSelectionMode: Bool = false
    /// この項目が選択されているかどうかを示します。
    var isSelected: Bool = false
    /// 一括処理実行中など選択切り替えを抑止するかどうかを示します。
    var isSelectionDisabled: Bool = false
    /// 手動アップロード操作を表示するかです。
    let canUpload: Bool
    /// 端末容量解放ボタンを表示するかです。
    let canReleaseRawCache: Bool
    /// 送信中のセッションIDです。どれも送信中でなければ `nil`。
    let uploadingSessionID: ConnectionSessionID?
    /// 送信中アップロードの進捗(0〜1)です。
    let uploadProgress: Double?
    /// 項目の操作をApplicationへ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 選択対象にできる終了済みセッションかどうかを返します。
    private var isSelectableSession: Bool {
        session.status != .connected && session.endedAt != nil
    }

    /// 詳細導線または複数選択切替と、表示条件を満たす保管操作を `.insetGrouped` の行として並べます。
    ///
    /// 責務: 通常時は `IOSConnectionHistoryRoute.sessionDetail` への遷移行と保管操作を、選択モード時は選択トグル行を配置します。
    @ViewBuilder
    var body: some View {
        if isSelectionMode {
            selectionRow
        } else {
            NavigationLink(value: IOSConnectionHistoryRoute.sessionDetail(session.id)) {
                IOSConnectionHistoryVehicleSessionsRow(session: session)
            }
            .accessibilityIdentifier("ios-history-session-\(session.id.rawValue.uuidString)")
            if canUpload {
                IOSConnectionHistoryVehicleSessionsUploadAction(
                    session: session,
                    uploadingSessionID: uploadingSessionID,
                    uploadProgress: uploadProgress,
                    send: send
                )
            }
            if canReleaseRawCache {
                releaseRawButton
            }
        }
    }

    /// 複数選択モード時のタップ選択行です。
    private var selectionRow: some View {
        Button {
            send(.batchSelectionToggled(session.id))
        } label: {
            IOSConnectionHistoryVehicleSessionsRow(
                session: session,
                isSelectionMode: true,
                isSelected: isSelected
            )
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isSelectionDisabled || !isSelectableSession)
        .listRowBackground(isSelected ? DesignColorTokens.accentCyan.opacity(0.10) : nil)
        .accessibilityIdentifier("ios-history-session-\(session.id.rawValue.uuidString)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }

    /// 端末のRawを削除して容量を解放する操作です。
    private var releaseRawButton: some View {
        Button {
            send(.localRawRemovalRequested(session.id))
        } label: {
            Label("history.raw.remove.button", systemImage: "externaldrive.badge.minus")
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("ios-history-release-raw-\(session.id.rawValue.uuidString)")
    }
}
#endif
