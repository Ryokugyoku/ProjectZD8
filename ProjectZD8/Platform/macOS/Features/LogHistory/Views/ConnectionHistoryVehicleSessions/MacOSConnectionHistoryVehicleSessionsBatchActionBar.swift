#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS 車両別セッション一覧の複数選択モード時に上部へ常時表示する一括操作バーです。
struct MacOSConnectionHistoryVehicleSessionsBatchActionBar: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 対象車両グループの識別子です。
    let groupID: ConnectionHistoryVehicleGroupID
    /// 現在一覧に表示されているセッション ID 列です。
    let visibleSessionIDs: [ConnectionSessionID]
    /// 現在の接続履歴状態です。
    let state: ConnectionHistoryState
    /// 選択・一括操作のアクションを Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 一括実行中の進捗表示または選択件数・全選択/解除・4種一括ボタンを描画します。
    ///
    /// 責務: 選択状態に応じた一括操作の実行導線と実行中の進捗・中止導線を提供します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            if let progress = state.batchOperation.runningProgress {
                runningProgressContent(progress)
            } else {
                selectionControlsRow
                actionButtonsRow
            }
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        .frame(maxWidth: MacOSConnectionHistoryMetrics.detailMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-history-batch-action-bar")
    }

    /// 選択件数・全選択・選択解除の行です。
    ///
    /// 責務: 現在選択中の件数を等幅数字で表示し、表示対象の一括選択および選択解除を提供します。
    private var selectionControlsRow: some View {
        let allSelected = !visibleSessionIDs.isEmpty
            && visibleSessionIDs.allSatisfy { state.batchSelection.isSelected($0) }
        return HStack(spacing: DesignSpacingTokens.sm) {
            Text(verbatim: selectedCountText)
                .designNumericFont(DesignTypographyTokens.callout.weight(.semibold))
                .foregroundStyle(
                    state.batchSelection.hasSelection
                        ? DesignColorTokens.accentCyan
                        : DesignColorTokens.textSecondary
                )
            Spacer(minLength: DesignSpacingTokens.sm)
            Button("history.batch.select_all") {
                send(.batchSelectAllRequested(visibleSessionIDs))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(DesignColorTokens.accentCyan)
            .disabled(visibleSessionIDs.isEmpty || allSelected)
            .accessibilityIdentifier("macos-history-batch-select-all")

            Button("history.batch.deselect_all") {
                send(.batchDeselectAllRequested)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(!state.batchSelection.hasSelection)
            .accessibilityIdentifier("macos-history-batch-deselect-all")
        }
    }

    /// 4 種の一括操作ボタンを幅に応じて折り返し配置する行です。
    ///
    /// 責務: 選択中セッションの操作可否に従い、iCloud送信・容量解放・正式データ化・削除の各ボタンを配置します。
    private var actionButtonsRow: some View {
        let availability = state.batchActionAvailability(for: groupID)
        return DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.sm, verticalSpacing: DesignSpacingTokens.sm) {
            batchButton(
                titleKey: "history.batch.action.upload",
                systemImage: "icloud.and.arrow.up",
                tint: DesignColorTokens.accentCyan,
                isDisabled: !availability.canUpload,
                identifier: "macos-history-batch-upload"
            ) {
                send(.batchOperationRequested(.upload))
            }

            batchButton(
                titleKey: "history.batch.action.release_raw",
                systemImage: "externaldrive.badge.minus",
                tint: DesignColorTokens.warningPeakOrange,
                isDisabled: !availability.canReleaseRawCache,
                identifier: "macos-history-batch-release-raw"
            ) {
                send(.batchOperationRequested(.releaseRawCache))
            }

            batchButton(
                titleKey: "history.batch.action.stop_review",
                systemImage: "checkmark.shield",
                tint: DesignColorTokens.accentCyan,
                isDisabled: !availability.canReviewStop,
                identifier: "macos-history-batch-stop-review"
            ) {
                send(.batchOperationRequested(.reviewStop))
            }

            batchButton(
                titleKey: "history.batch.action.delete",
                systemImage: "trash",
                tint: DesignColorTokens.destructiveRed,
                isDisabled: !availability.canDelete,
                identifier: "macos-history-batch-delete"
            ) {
                send(.batchOperationRequested(.delete))
            }
        }
    }

    /// 一括操作の実行中進捗とキャンセルボタンを描画します。
    ///
    /// 責務: 完了件数/総件数のプログレスバー・数値表示と途中中止ボタンを配置します。
    /// - Parameter progress: 実行中の操作種別・完了件数・合計件数。
    /// - Returns: 進捗と中止ボタンを含む行ビュー。
    private func runningProgressContent(
        _ progress: (kind: ConnectionHistoryBatchOperationKind, completedCount: Int, totalCount: Int)
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            ProgressView(
                value: Double(progress.completedCount),
                total: Double(max(1, progress.totalCount))
            )
            .progressViewStyle(.linear)
            .tint(DesignColorTokens.accentCyan)

            Text(verbatim: runningProgressText(completed: progress.completedCount, total: progress.totalCount))
                .designNumericFont(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)

            Button("history.batch.cancel") {
                send(.batchExecutionCancelled)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(DesignColorTokens.warningPeakOrange)
            .accessibilityIdentifier("macos-history-batch-cancel")
        }
    }

    /// 共通スタイルを適用した一括操作ボタンを構築します。
    ///
    /// 責務: 1 種類の一括操作ボタンの色・アイコン・無効化状態・テスト識別子を統一設定します。
    private func batchButton(
        titleKey: LocalizedStringKey,
        systemImage: String,
        tint: Color,
        isDisabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(titleKey, systemImage: systemImage)
        }
        .buttonStyle(.bordered)
        .tint(tint)
        .disabled(isDisabled)
        .accessibilityIdentifier(identifier)
    }

    /// 選択件数テキストを環境ロケールに従って整形します。
    ///
    /// 責務: `history.batch.selected_count` へ選択件数を埋め込んだ文字列を返します。
    private var selectedCountText: String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.batch.selected_count",
            locale: locale
        )
        return String(format: format, locale: locale, Int64(max(0, state.batchSelection.selectedCount)))
    }

    /// 実行中進捗テキストを環境ロケールに従って整形します。
    ///
    /// 責務: `history.batch.running.progress` へ完了件数と合計件数を埋め込んだ文字列を返します。
    private func runningProgressText(completed: Int, total: Int) -> String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.batch.running.progress",
            locale: locale
        )
        return String(
            format: format,
            locale: locale,
            Int64(max(0, completed)),
            Int64(max(0, total))
        )
    }
}
#endif
