#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の交通規制データの管理画面で、「更新を確認」ボタン・一括更新導線・一括進捗・結果を描画します。
///
/// ボタンの可否と文言の選択は `RoadRegulationCatalogHeaderContent` が持ち、この型は描画と操作の通知だけを行います。
struct MacOSRoadRegulationDataCatalogHeader: View {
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

    /// 更新確認・状態表示・一括更新導線・進捗を縦に並べて描画します。
    ///
    /// 責務: 確認行を最上段に置き、要更新県がある時は一括更新ボタン、一括実行中・部分失敗・完了時は各カードを描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            checkHeaderRow
            batchStatusSection
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: content.batchImport.phase)
    }

    /// 「更新を確認」ボタン・確認状態・一括更新ボタンを並べた上段行です。
    private var checkHeaderRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Button(action: check) {
                Label(
                    LocalizedStringKey(RoadRegulationCatalogHeaderContent.buttonKey),
                    systemImage: "arrow.triangle.2.circlepath"
                )
            }
            .buttonStyle(.bordered)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!content.canCheck)
            .accessibilityIdentifier("macos-road-regulation-check-updates")

            if let statusKey = content.statusKey {
                statusRow(key: statusKey)
            }
            Spacer(minLength: 0)
            if content.showsBatchUpdate {
                batchUpdateButton
            }
        }
    }

    /// 「更新がある都道府県を一括更新（◯県）」ボタンです。
    private var batchUpdateButton: some View {
        Button(action: batchUpdate) {
            Label {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(RoadRegulationCatalogHeaderContent.batchUpdateButtonKey))
                    Text("road_regulation.batch.prefecture_count \(content.updatableCount)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                }
            } icon: {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
            }
        }
        .buttonStyle(.borderedProminent)
        .tint(DesignColorTokens.accentCyan)
        .disabled(!content.canBatchUpdate)
        .accessibilityIdentifier("macos-road-regulation-batch-update")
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

    /// 確認の状態の 1 行を作ります。
    ///
    /// 責務: 確認中なら進行中の印、失敗なら注意の印、確認済みなら完了の印を文言の前に置きます。
    /// - Parameter key: 状態の文言キー。
    /// - Returns: 状態の 1 行。
    private func statusRow(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            if content.isChecking {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: content.isFailure ? "exclamationmark.triangle.fill" : "checkmark.circle")
                    .foregroundStyle(
                        content.isFailure ? DesignColorTokens.warningPeakOrange : DesignColorTokens.textSecondary
                    )
            }
            Text(LocalizedStringKey(key))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(DesignTypographyTokens.caption)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("macos-road-regulation-catalog-status")
    }

    /// 一括更新の進行中カードを作ります。
    ///
    /// 責務: 対象県・段階・全体進捗率と中止ボタンをシアン強調で描画します。
    /// - Parameter statusKey: 現在の段階を表す文言キー。
    /// - Returns: 進行中カード。
    private func batchProgressCard(statusKey: String) -> some View {
        let batch = content.batchImport
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.sm) {
                Text(LocalizedStringKey(batchTextKeys.settingsUpdatingProgressKey()))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(verbatim: batchStepCountText(batch))
                    .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer(minLength: 0)
                if batch.isRunning {
                    Button(LocalizedStringKey(batchTextKeys.cancelButtonKey()), action: cancelBatch)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .tint(DesignColorTokens.warningPeakOrange)
                        .accessibilityIdentifier("macos-road-regulation-batch-cancel")
                }
            }
            batchProgressDetailRow(batch: batch, statusKey: statusKey)
            if batch.totalCount > 0 {
                ProgressView(value: batch.overallProgress)
                    .tint(DesignColorTokens.accentCyan)
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.accentCyan.opacity(0.08),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-road-regulation-batch-progress")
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
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(statusKey))
                        .font(DesignTypographyTokens.caption.weight(.semibold))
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
                Spacer(minLength: 0)
            }
            batchFailureActions
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-road-regulation-batch-failure")
    }

    /// 部分失敗カードの操作ボタン行です。
    private var batchFailureActions: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let retryKey = content.batchRetryActionKey {
                Button(LocalizedStringKey(retryKey), action: retryBatch)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("macos-road-regulation-batch-retry")
            }
            Button("common.close", action: dismissBatchResult)
                .accessibilityIdentifier("macos-road-regulation-batch-dismiss")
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
            Text(LocalizedStringKey(statusKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text("road_regulation.batch.completed.count \(completedCount)")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            Button("common.close", action: dismissBatchResult)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("macos-road-regulation-batch-dismiss")
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-road-regulation-batch-completed")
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
