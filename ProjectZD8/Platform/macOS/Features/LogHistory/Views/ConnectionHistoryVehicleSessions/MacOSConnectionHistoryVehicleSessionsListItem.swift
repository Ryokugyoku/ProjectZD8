#if os(macOS)
import AppKit
import SwiftUI
import ZD8Domain

/// 1 件のセッション行へ詳細導線または複数選択操作と、必要なアップロード・端末容量解放操作を並べた一覧項目です。
struct MacOSConnectionHistoryVehicleSessionsListItem: View {
    /// 表示する終了済みセッションです。
    let session: ConnectionSession
    /// 手動アップロードボタンを表示するかです。
    let canUpload: Bool
    /// 端末容量解放ボタンを表示するかです。
    let canReleaseRawCache: Bool
    /// アップロード中のセッション ID です。どれも送信中でなければ `nil`。
    let uploadingSessionID: ConnectionSessionID?
    /// 送信中アップロードの進捗（0〜1）です。
    let uploadProgress: Double?
    /// 複数選択モードが有効かどうかです。
    var isSelectionMode: Bool = false
    /// このセッションが現在選択状態にあるかどうかです。
    var isSelected: Bool = false
    /// 一括処理が実行中かどうかです。
    var isBatchOperationRunning: Bool = false
    /// 範囲選択計算に用いる現在一覧の表示順セッション ID 列です。
    var visibleSessionIDs: [ConnectionSessionID] = []
    /// 現在の複数選択状態です。
    var batchSelection: ConnectionHistoryBatchSelectionState = ConnectionHistoryBatchSelectionState()
    /// 行の操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 詳細導線または選択ボタンと、通常時の保管操作ボタンを横に並べます。
    ///
    /// 責務: 選択モード時は詳細遷移を抑止して行クリックを選択操作へ切り替え、通常時は詳細遷移と個別操作を配置します。
    var body: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if isSelectionMode {
                selectionRowButton
            } else {
                NavigationLink(value: MacOSConnectionHistoryRoute.sessionDetail(session.id)) {
                    MacOSConnectionHistoryVehicleSessionsRow(session: session)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("macos-history-session-\(session.id.rawValue.uuidString)")
                if canUpload { uploadButton }
                if canReleaseRawCache { releaseRawButton }
            }
        }
    }

    /// 複数選択モード時に表示する行選択ボタンです。
    ///
    /// 責務: 記録中セッションを無効化した上でクリック時の Command/Shift 修飾キーを解決して選択更新を送出します。
    private var selectionRowButton: some View {
        let isSelectable = session.status != .connected && session.endedAt != nil
        return Button {
            handleSelectionClick()
        } label: {
            MacOSConnectionHistoryVehicleSessionsRow(
                session: session,
                isSelectionMode: true,
                isSelected: isSelected,
                isSelectionDisabled: !isSelectable
            )
        }
        .buttonStyle(.plain)
        .disabled(!isSelectable || isBatchOperationRunning)
        .accessibilityIdentifier("macos-history-session-\(session.id.rawValue.uuidString)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// クリック時の AppKit 修飾キー状態を純粋範囲選択ロジックへ渡してアクションを送出します。
    ///
    /// 責務: `NSEvent.modifierFlags` から Command / Shift 状態を抽出し、範囲選択またはトグルを発行します。
    private func handleSelectionClick() {
        let flags = NSEvent.modifierFlags
        let selector = MacOSConnectionHistoryBatchRangeSelector()
        let action = selector.action(
            forClickOn: session.id,
            visibleSessionIDs: visibleSessionIDs,
            selection: batchSelection,
            isCommandPressed: flags.contains(.command),
            isShiftPressed: flags.contains(.shift)
        )
        send(action)
    }

    /// 端末容量解放の個別操作ボタンです。
    private var releaseRawButton: some View {
        Button {
            send(.localRawRemovalRequested(session.id))
        } label: {
            Label("history.raw.remove.button", systemImage: "externaldrive.badge.minus")
        }
        .buttonStyle(.bordered)
        .tint(DesignColorTokens.warningPeakOrange)
        .disabled(isBatchOperationRunning)
        .accessibilityIdentifier("macos-history-release-raw-\(session.id.rawValue.uuidString)")
    }

    /// 手動 iCloud アップロードの操作と、送信中の進捗表示です。
    private var uploadButton: some View {
        Button {
            send(.sessionUploadRequested(session.id))
        } label: {
            if uploadingSessionID == session.id {
                HStack(spacing: DesignSpacingTokens.sm) {
                    ProgressView(value: uploadProgress ?? 0, total: 1)
                        .progressViewStyle(.linear)
                        .frame(width: MacOSConnectionHistoryMetrics.uploadProgressWidth)
                    Text(uploadProgress ?? 0, format: .percent.precision(.fractionLength(0)))
                        .designNumericFont(DesignTypographyTokens.caption)
                }
            } else {
                Label("history.upload.button", systemImage: "icloud.and.arrow.up")
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .disabled(uploadingSessionID != nil || isBatchOperationRunning)
        .accessibilityIdentifier("macos-history-upload-\(session.id.rawValue.uuidString)")
    }
}
#endif
