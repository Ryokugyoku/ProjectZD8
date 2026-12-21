#if os(iOS)
import SwiftUI
import ZD8Domain

/// 1件のセッション行へ詳細導線、必要なアップロード、端末容量解放操作を縦に並べた一覧項目です。
struct IOSConnectionHistoryVehicleSessionsListItem: View {
    /// 表示する終了済みセッションです。
    let session: ConnectionSession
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

    /// 詳細導線と、表示条件を満たす操作を `.insetGrouped` の行として並べます。
    ///
    /// 責務: 1件の終了済みセッションを `IOSConnectionHistoryRoute.sessionDetail` への遷移行と保管操作行へ配置します。
    @ViewBuilder
    var body: some View {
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
