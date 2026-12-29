#if os(iOS)
import SwiftUI
import ZD8Domain

/// 複数選択モード中の下部に表示する選択件数・全選択切替・一括操作ツールバーです。
struct IOSConnectionHistoryVehicleSessionsBatchActionBar: View {
    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// 現在の複数選択状態です。
    let selectionState: ConnectionHistoryBatchSelectionState
    /// 一括操作の進行状態です。
    let operationState: ConnectionHistoryBatchOperationState
    /// 選択中セッションに対する4種の一括操作可否です。
    let availability: ConnectionHistoryBatchActionAvailability
    /// 現在表示中の選択可能セッションID一覧です。
    let visibleSessionIDs: [ConnectionSessionID]
    /// 一括操作・選択操作を Application へ通知します。
    let send: (ConnectionHistoryAction) -> Void

    /// 表示中の全セッションが選択されているかどうかです。
    private var areAllVisibleSelected: Bool {
        !visibleSessionIDs.isEmpty && visibleSessionIDs.allSatisfy { selectionState.selectedSessionIDs.contains($0) }
    }

    /// 実行中は進捗と中止ボタン、待機中は選択情報と4種の一括操作ボタンを描画します。
    ///
    /// 責務: Control Layer の Liquid Glass 操作面として、片手で押しやすい一括操作バーを画面下部に配置します。
    var body: some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            if let progress = operationState.runningProgress {
                runningContent(completedCount: progress.completedCount, totalCount: progress.totalCount)
            } else {
                selectionHeader
                actionButtonsRow
            }
        }
        .padding(DesignSpacingTokens.md)
        .designSurface(.controlGlass(cornerRadius: DesignRadiusTokens.lg))
        .padding(.horizontal, DesignSpacingTokens.lg)
        .padding(.bottom, DesignSpacingTokens.sm)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-history-batch-action-bar")
    }

    /// 実行中の線形進捗バーと中止ボタンです。
    ///
    /// 責務: 進行中の処理件数と合計件数を等幅数字で表示し、中止操作を提供します。
    private func runningContent(completedCount: Int, totalCount: Int) -> some View {
        VStack(spacing: DesignSpacingTokens.sm) {
            ProgressView(value: Double(completedCount), total: Double(max(1, totalCount)))
                .progressViewStyle(.linear)
                .tint(DesignColorTokens.accentCyan)
            HStack {
                Text(runningProgressText(completedCount: completedCount, totalCount: totalCount))
                    .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer()
                Button("history.batch.cancel") {
                    send(.batchExecutionCancelled)
                }
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .frame(minHeight: 44)
                .accessibilityIdentifier("ios-history-batch-cancel")
            }
        }
    }

    /// 選択件数表示とすべて選択／選択解除の切り替え行です。
    private var selectionHeader: some View {
        HStack {
            Text(selectedCountText)
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .accessibilityIdentifier("ios-history-batch-selected-count")
            Spacer()
            Button(areAllVisibleSelected ? "history.batch.deselect_all" : "history.batch.select_all") {
                if areAllVisibleSelected {
                    send(.batchDeselectAllRequested)
                } else {
                    send(.batchSelectAllRequested(visibleSessionIDs))
                }
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .foregroundStyle(DesignColorTokens.accentCyan)
            .disabled(visibleSessionIDs.isEmpty)
            .frame(minHeight: 44)
            .accessibilityIdentifier("ios-history-batch-select-all-toggle")
        }
    }

    /// 4種類の一括操作ボタンを均等幅で並べた行です。
    private var actionButtonsRow: some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            batchActionButton(
                titleKey: "history.batch.action.upload",
                systemImage: "icloud.and.arrow.up",
                tint: DesignColorTokens.accentCyan,
                isEnabled: availability.canUpload,
                identifier: "ios-history-batch-action-upload"
            ) { send(.batchOperationRequested(.upload)) }

            batchActionButton(
                titleKey: "history.batch.action.stop_review",
                systemImage: "checkmark.seal",
                tint: DesignColorTokens.accentCyan,
                isEnabled: availability.canReviewStop,
                identifier: "ios-history-batch-action-stop-review"
            ) { send(.batchOperationRequested(.reviewStop)) }

            batchActionButton(
                titleKey: "history.batch.action.release_raw",
                systemImage: "externaldrive.badge.minus",
                tint: DesignColorTokens.warningPeakOrange,
                isEnabled: availability.canReleaseRawCache,
                identifier: "ios-history-batch-action-release-raw"
            ) { send(.batchOperationRequested(.releaseRawCache)) }

            batchActionButton(
                titleKey: "history.batch.action.delete",
                systemImage: "trash",
                tint: DesignColorTokens.destructiveRed,
                isEnabled: availability.canDelete,
                identifier: "ios-history-batch-action-delete"
            ) { send(.batchOperationRequested(.delete)) }
        }
    }

    /// 1件の一括操作ボタンを生成します。
    ///
    /// 責務: 44pt 以上のタップ領域と共通レイアウト・色調を持つ一括操作ボタンを構築します。
    private func batchActionButton(
        titleKey: LocalizedStringKey,
        systemImage: String,
        tint: Color,
        isEnabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: DesignSpacingTokens.xs) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                Text(titleKey)
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(isEnabled ? tint : DesignColorTokens.textTertiary)
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityIdentifier(identifier)
    }

    /// 選択件数のローカライズ済み文字列です。
    private var selectedCountText: String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.batch.selected_count",
            locale: locale
        )
        return String(format: format, locale: locale, Int64(selectionState.selectedCount))
    }

    /// 実行中進捗件数のローカライズ済み文字列です。
    ///
    /// 責務: 完了件数と合計件数を現在ロケール向けの進捗文字列へ整形します。
    private func runningProgressText(completedCount: Int, totalCount: Int) -> String {
        let format = ConnectionHistoryLocalizationBundle.localizedString(
            "history.batch.running.progress",
            locale: locale
        )
        return String(format: format, locale: locale, Int64(completedCount), Int64(totalCount))
    }
}
#endif
