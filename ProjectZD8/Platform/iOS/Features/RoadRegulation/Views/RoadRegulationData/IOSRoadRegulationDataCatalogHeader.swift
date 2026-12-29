#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOSの交通規制データの管理画面で、「更新を確認」ボタン・一括更新導線・一括進捗・結果を描画します。
///
/// ボタンの可否と文言の選択は `RoadRegulationCatalogHeaderContent` が持ち、この型は描画と操作の通知だけを行います。
struct IOSRoadRegulationDataCatalogHeader: View {
    /// 視差効果やアニメーションを控えるシステム設定です。
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 欄に出す内容です。
    let content: RoadRegulationCatalogHeaderContent
    /// 進捗率などの数値を整形するフォーマッターです。
    let formatter: RoadRegulationSettingsTextFormatter
    /// 「更新を確認」が押されたことを通知するクロージャです。
    let check: () -> Void
    /// 「更新がある都道府県を一括更新」が押されたことを通知するクロージャです。
    let batchUpdate: () -> Void
    /// 一括更新の中止が押されたことを通知するクロージャです。
    let cancelBatch: () -> Void
    /// 一括更新の再試行が押されたことを通知するクロージャです。
    let retryBatch: () -> Void
    /// 一括更新の完了・失敗表示の閉じ操作を通知するクロージャです。
    let dismissBatchResult: () -> Void

    /// 一括取り込み状態の文言キー選択器です。
    private let batchTextKeys = RoadRegulationBatchImportTextKeys()

    /// ボタン・確認状態・一括更新導線・進捗を縦に並べた欄を提供します。
    ///
    /// 責務: 確認操作と状態に加え、要更新県がある時は一括更新ボタン、実行中・失敗・完了時は各カードを描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationDataMetrics.catalogHeaderSpacing) {
            checkUpdatesButton
            if let statusKey = content.statusKey {
                statusRow(key: statusKey)
            }
            if content.showsBatchUpdate {
                batchUpdateButton
            }
            batchStatusSection
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: content.batchImport.phase)
    }

    /// 「更新を確認」ボタンです。
    private var checkUpdatesButton: some View {
        Button(action: check) {
            Label(LocalizedStringKey(RoadRegulationCatalogHeaderContent.buttonKey), systemImage: "arrow.triangle.2.circlepath")
                .font(DesignTypographyTokens.cardTitle)
        }
        .buttonStyle(.borderless)
        .tint(DesignColorTokens.accentCyan)
        .disabled(!content.canCheck)
        .accessibilityIdentifier("ios-road-regulation-check-updates")
    }

    /// 「更新がある都道府県を一括更新（◯県）」ボタンです。
    private var batchUpdateButton: some View {
        Button(action: batchUpdate) {
            Label {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(RoadRegulationCatalogHeaderContent.batchUpdateButtonKey))
                    Text("road_regulation.batch.prefecture_count \(content.updatableCount)")
                        .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                }
            } icon: {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
            }
            .font(DesignTypographyTokens.subheadline.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .disabled(!content.canBatchUpdate)
        .accessibilityIdentifier("ios-road-regulation-batch-update")
    }

    /// 一括更新の進行中・部分失敗・完了状態に応じた補助カードです。
    @ViewBuilder
    private var batchStatusSection: some View {
        if content.batchImport.isActive, let statusKey = content.batchStatusKey {
            batchProgressCard(statusKey: statusKey)
        } else if content.batchImport.phase.isPartiallyFailed, let statusKey = content.batchStatusKey {
            batchFailureCard(statusKey: statusKey)
        } else if case let .completed(completedCount) = content.batchImport.phase, let statusKey = content.batchStatusKey {
            batchCompletedCard(statusKey: statusKey, completedCount: completedCount)
        }
    }

    /// 確認の状態の1行を作ります。
    ///
    /// 責務: 確認中なら進行中の印、失敗なら注意の印、確認済みなら完了の印を文言の前に置きます。
    /// - Parameter key: 状態の文言キー。
    /// - Returns: 状態の1行。
    private func statusRow(key: String) -> some View {
        HStack(spacing: IOSRoadRegulationDataMetrics.catalogHeaderSpacing) {
            if content.isChecking {
                ProgressView()
                    .tint(DesignColorTokens.accentCyan)
            } else {
                Image(systemName: content.isFailure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .foregroundStyle(
                        content.isFailure
                            ? DesignColorTokens.warningPeakOrange
                            : DesignColorTokens.connectedGreen
                    )
            }
            Text(LocalizedStringKey(key))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(DesignTypographyTokens.footnote)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ios-road-regulation-catalog-status")
    }

    /// 一括更新の進行中カードを作ります。
    ///
    /// 責務: 対象県・段階・全体進捗率と中止ボタンをシアン強調で描画します。
    /// - Parameter statusKey: 現在の段階を表す文言キー。
    /// - Returns: 進行中カード。
    private func batchProgressCard(statusKey: String) -> some View {
        let batch = content.batchImport
        return VStack(alignment: .leading, spacing: IOSRoadRegulationDataMetrics.progressSpacing) {
            HStack {
                Text(LocalizedStringKey(batchTextKeys.settingsUpdatingProgressKey()))
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: batchStepCountText(batch))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            batchProgressDetailRow(batch: batch, statusKey: statusKey)
            if batch.totalCount > 0 {
                ProgressView(value: batch.overallProgress)
                    .tint(DesignColorTokens.accentCyan)
            }
            if batch.isRunning {
                Button(action: cancelBatch) {
                    Label(LocalizedStringKey(batchTextKeys.cancelButtonKey()), systemImage: "xmark.circle.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(DesignColorTokens.warningPeakOrange)
                .accessibilityIdentifier("ios-road-regulation-batch-cancel")
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.accentCyan.opacity(0.08),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-road-regulation-batch-progress")
    }

    /// 進行中カード内の対象県・段階・進捗率行を作ります。
    ///
    /// 責務: 現在処理中の都道府県名（ある場合）と段階文言、および進捗パーセントを並べます。
    private func batchProgressDetailRow(batch: RoadRegulationBatchImportState, statusKey: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if let prefecture = batch.currentPrefecture {
                Text(LocalizedStringKey(batchTextKeys.prefectureNameKey(for: prefecture)))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            } else {
                ProgressView()
                    .tint(DesignColorTokens.accentCyan)
                    .controlSize(.small)
            }
            Text(LocalizedStringKey(statusKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            if batch.totalCount > 0 {
                Text(verbatim: formatter.progressPercentText(batch.overallProgress))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        }
    }

    /// 一括更新の部分失敗カードを作ります。
    ///
    /// 責務: 失敗見出し・失敗県名・エラー詳細・完了済み保持注記と、再試行・閉じるボタンを描画します。
    /// - Parameter statusKey: 失敗見出しの文言キー。
    /// - Returns: 失敗カード。
    private func batchFailureCard(statusKey: String) -> some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationDataMetrics.progressSpacing) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(statusKey))
                        .font(DesignTypographyTokens.footnote.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    if let failed = content.batchImport.failedPrefecture {
                        Text(LocalizedStringKey(batchTextKeys.prefectureNameKey(for: failed)))
                            .font(DesignTypographyTokens.caption.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    }
                    if let errorKey = content.batchFailureErrorKey {
                        Text(LocalizedStringKey(errorKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let partialKey = content.batchPartialKeptNoticeKey {
                        Text(LocalizedStringKey(partialKey))
                            .font(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            batchFailureActions
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-road-regulation-batch-failure")
    }

    /// 部分失敗カードの操作ボタン行です。
    private var batchFailureActions: some View {
        HStack(spacing: IOSRoadRegulationDataMetrics.buttonSpacing) {
            if let retryKey = content.batchRetryActionKey {
                Button(action: retryBatch) {
                    Label(LocalizedStringKey(retryKey), systemImage: "arrow.clockwise")
                }
                .tint(DesignColorTokens.accentCyan)
                .accessibilityIdentifier("ios-road-regulation-batch-retry")
            }
            Button("common.close", action: dismissBatchResult)
                .tint(DesignColorTokens.textSecondary)
                .accessibilityIdentifier("ios-road-regulation-batch-dismiss")
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    /// 一括更新の完了カードを作ります。
    ///
    /// 責務: 完了アイコン・完了見出し・取り込み件数と閉じるボタンを描画します。
    /// - Parameters:
    ///   - statusKey: 完了見出しの文言キー。
    ///   - completedCount: 完了した県数。
    /// - Returns: 完了カード。
    private func batchCompletedCard(statusKey: String, completedCount: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(DesignColorTokens.connectedGreen)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(statusKey))
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text("road_regulation.batch.completed.count \(completedCount)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            Spacer(minLength: 0)
            Button("common.close", action: dismissBatchResult)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ios-road-regulation-batch-dismiss")
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-road-regulation-batch-completed")
    }

    /// 一括取り込みのステップ表記（例：`2 / 3`）を返します。
    ///
    /// 責務: 処理中のステップ番号があればそれを、無ければ完了済み県数を分母と並べて返します。
    private func batchStepCountText(_ batch: RoadRegulationBatchImportState) -> String {
        let step = batch.currentStepNumber > 0 ? batch.currentStepNumber : batch.completedCount
        return "\(step) / \(batch.totalCount)"
    }
}
#endif
