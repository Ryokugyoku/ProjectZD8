#if os(iOS)
import SwiftUI
import ZD8Domain

/// iPhone の解析画面「交通規制との照合」セクションに表示する、通過都道府県の取得・更新案内および進捗バナーです。
struct IOSSessionLogAnalysisRoadRegulationBatchCard: View {
    /// 走行軌跡から検出された未取得・要更新の通過都道府県です。
    let availability: SessionRoadRegulationPrefectureAvailability
    /// 一括取得の進行状態スナップショットです。
    let batchImport: SessionRoadRegulationBatchImportSnapshot
    /// 一括取得を新規開始できるかどうかです。
    let canStartBatchImport: Bool
    /// 一括取得／更新の開始要求を送出します。
    let onStartImport: () -> Void
    /// 失敗停止中の残余県の再試行要求を送出します。
    let onRetry: () -> Void
    /// 進行中の一括取得の中止要求を送出します。
    let onCancel: () -> Void
    /// 完了・失敗表示を閉じる要求を送出します。
    let onDismiss: () -> Void

    /// 画面の環境ロケールです。
    @Environment(\.locale) private var locale
    /// ユーザーの動きを減らす設定です。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// 現在のフェーズに応じた案内カードまたは進捗・結果バナーを描画します。
    ///
    /// 責務: 一括取得の位相に応じて未取得／要更新案内・進捗・部分失敗・完了のいずれかを切り替えて表示します。
    var body: some View {
        Group {
            switch batchImport.phase {
            case .idle:
                if availability.hasActionablePrefectures {
                    guideContent
                }
            case .fetchingCatalog, .importing, .cancelling:
                progressContent
            case let .partiallyFailed(failedPrefecture, errorKey):
                failureContent(failedPrefecture: failedPrefecture, errorKey: errorKey)
            case let .completed(completedCount):
                if availability.hasActionablePrefectures {
                    guideContent
                } else {
                    completedContent(completedCount: completedCount)
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            DesignColorTokens.backgroundSecondary,
            in: DesignRadiusTokens.shape(DesignRadiusTokens.md)
        )
        .overlay {
            DesignRadiusTokens.shape(DesignRadiusTokens.md)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: IOSRoadRegulationReviewMetrics.rowBorderWidth)
        }
        .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.2), value: batchImport.phase)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-analysis-road-regulation-batch-card")
    }

    /// 未取得・要更新の通過都道府県を案内し、ワンタップ取得を開始するカード本体です。
    private var guideContent: some View {
        let keys = guideTextKeys
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Label {
                Text(LocalizedStringKey(keys.title))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
            }

            Text(LocalizedStringKey(keys.message))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            prefectureChipGrid

            Button(action: onStartImport) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Image(systemName: guideActionImageName)
                    Text(LocalizedStringKey(keys.action))
                    Text(verbatim: "(\(formattedCount(availability.targetCount)))")
                        .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!canStartBatchImport)
            .accessibilityIdentifier("ios-analysis-road-regulation-batch-import")
        }
    }

    /// 一括取得中および中止待機中の進捗バナー本体です。
    private var progressContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                if let currentPrefecture = batchImport.currentPrefecture {
                    Text(LocalizedStringKey(prefectureKey(for: currentPrefecture)))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                } else {
                    ProgressView()
                        .tint(DesignColorTokens.accentCyan)
                        .controlSize(.small)
                    Text(LocalizedStringKey(activeStatusKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                Spacer(minLength: 0)
                if batchImport.totalCount > 0 {
                    Text(verbatim: stepProgressText)
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }

            if batchImport.currentPrefecture != nil || batchImport.phase == .cancelling {
                ProgressView(value: batchImport.overallProgress, total: 1)
                    .progressViewStyle(.linear)
                    .tint(DesignColorTokens.accentCyan)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(batchImport.currentDetailKey ?? activeStatusKey))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Text(batchImport.overallProgress.formatted(.percent.precision(.fractionLength(0)).locale(locale)))
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.accentCyan)
                }
                .font(DesignTypographyTokens.caption)
            }

            if batchImport.isRunning {
                Button(action: onCancel) {
                    Label("road_regulation.data.cancel", systemImage: "xmark.circle.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(DesignColorTokens.warningPeakOrange)
                .accessibilityIdentifier("ios-analysis-road-regulation-batch-cancel")
            }
        }
    }

    /// 失敗または部分失敗時に完了済み保持と再試行を案内するバナー本体です。
    ///
    /// 責務: 失敗対象とエラー理由を示し、残余県の再試行と結果閉じ操作を提供します。
    /// - Parameters:
    ///   - failedPrefecture: 失敗した都道府県（一覧取得失敗時は `nil`）。
    ///   - errorKey: エラー理由の文言キー。
    private func failureContent(
        failedPrefecture: JapanesePrefectureCode?,
        errorKey: String
    ) -> some View {
        let titleKey = failedPrefecture == nil
            ? "road_regulation.batch.failure.catalog_title"
            : "road_regulation.batch.failure.prefecture_title"
        let retryKey = batchImport.hasPartialSuccess
            ? "road_regulation.batch.failure.retry_remaining"
            : "road_regulation.batch.failure.retry_all"

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Label {
                Text(LocalizedStringKey(titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(
                        batchImport.canRetry ? DesignColorTokens.warningPeakOrange : DesignColorTokens.destructiveRed
                    )
            }

            if let failedPrefecture {
                Text(LocalizedStringKey(prefectureKey(for: failedPrefecture)))
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
            }

            Text(LocalizedStringKey(errorKey))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if batchImport.hasPartialSuccess {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(DesignColorTokens.connectedGreen)
                    Text(LocalizedStringKey("road_regulation.batch.failure.partial_kept"))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: "(\(formattedCount(batchImport.completedCount)) / \(formattedCount(batchImport.totalCount)))")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                .font(DesignTypographyTokens.caption)
            }

            HStack(spacing: DesignSpacingTokens.sm) {
                if batchImport.canRetry {
                    Button(action: onRetry) {
                        HStack(spacing: DesignSpacingTokens.xs) {
                            Image(systemName: "arrow.clockwise")
                            Text(LocalizedStringKey(retryKey))
                            Text(verbatim: "(\(formattedCount(batchImport.remainingPrefectures.count)))")
                                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("ios-analysis-road-regulation-batch-retry")
                }

                Button("common.close", action: onDismiss)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("ios-analysis-road-regulation-batch-dismiss")
            }
        }
    }

    /// すべての対象県の取り込みが完了したことを伝えるバナー本体です。
    ///
    /// 責務: 完了件数を示し、通知を閉じる操作を提供します。
    /// - Parameter completedCount: 取り込みが完了した県数。
    private func completedContent(completedCount: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(DesignColorTokens.connectedGreen)
            Text(LocalizedStringKey("road_regulation.batch.completed.title"))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "(\(formattedCount(completedCount)))")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            Button("common.close", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("ios-analysis-road-regulation-batch-dismiss")
        }
    }

    /// 未取得および要更新の通過都道府県名を折り返し配置するチップ一覧です。
    private var prefectureChipGrid: some View {
        DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.xs, verticalSpacing: DesignSpacingTokens.xs) {
            ForEach(availability.missingPrefectureCodes, id: \.rawValue) { code in
                prefectureChip(
                    code: code,
                    systemImage: "arrow.down.circle",
                    statusKey: "road_regulation.status.not_downloaded"
                )
            }
            ForEach(availability.outdatedPrefectureCodes, id: \.rawValue) { code in
                prefectureChip(
                    code: code,
                    systemImage: "arrow.triangle.2.circlepath",
                    statusKey: "road_regulation.status.update_available"
                )
            }
        }
    }

    /// 都道府県1件分の状態付きチップを描画します。
    ///
    /// 責務: 対象県の未取得または要更新アイコンとローカライズ済み県名をカプセル表示します。
    /// - Parameters:
    ///   - code: 対象の都道府県コード。
    ///   - systemImage: 状態を表す SF Symbols 名。
    ///   - statusKey: アクセシビリティ補足用の状態文言キー。
    private func prefectureChip(
        code: JapanesePrefectureCode,
        systemImage: String,
        statusKey: String
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: systemImage)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            Text(LocalizedStringKey(prefectureKey(for: code)))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .font(DesignTypographyTokens.caption.weight(.medium))
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, DesignSpacingTokens.xs)
        .background(DesignColorTokens.backgroundElevated, in: Capsule())
        .overlay {
            Capsule().strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(LocalizedStringKey(statusKey)))
    }

    /// 未取得・要更新の内訳に対応する見出し・説明・操作文言キーです。
    private var guideTextKeys: (title: String, message: String, action: String) {
        switch (availability.missingCount > 0, availability.outdatedCount > 0) {
        case (true, true):
            (
                "road_regulation.batch.guide.mixed.title",
                "road_regulation.batch.guide.mixed.message",
                "road_regulation.batch.guide.mixed.action"
            )
        case (true, false):
            (
                "road_regulation.batch.guide.missing.title",
                "road_regulation.batch.guide.missing.message",
                "road_regulation.batch.guide.missing.action"
            )
        case (false, true):
            (
                "road_regulation.batch.guide.outdated.title",
                "road_regulation.batch.guide.outdated.message",
                "road_regulation.batch.guide.outdated.action"
            )
        case (false, false):
            ("", "", "")
        }
    }

    /// 案内ボタンに添える SF Symbols 名です。
    private var guideActionImageName: String {
        availability.missingCount > 0 ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath"
    }

    /// 一覧取得中または中止待機中の文言キーです。
    private var activeStatusKey: String {
        batchImport.phase == .cancelling
            ? "road_regulation.batch.progress.cancelling"
            : "road_regulation.batch.progress.fetching_catalog"
    }

    /// 現在ステップ数と総数の進捗表記です。
    private var stepProgressText: String {
        "\(formattedCount(batchImport.currentStepNumber)) / \(formattedCount(batchImport.totalCount))"
    }

    /// 都道府県コードに対応するローカライズキーを返します。
    ///
    /// 責務: `road_regulation.prefecture.XX` 形式のキー文字列を組み立てます。
    /// - Parameter code: 都道府県コード。
    private func prefectureKey(for code: JapanesePrefectureCode) -> String {
        "road_regulation.prefecture.\(code.twoDigitText)"
    }

    /// 整数値を現在の環境ロケールで整形します。
    ///
    /// 責務: 県数やステップ数を環境ロケールに従って整形します。
    /// - Parameter count: 整形対象の整数。
    private func formattedCount(_ count: Int) -> String {
        count.formatted(.number.locale(locale))
    }
}
#endif
