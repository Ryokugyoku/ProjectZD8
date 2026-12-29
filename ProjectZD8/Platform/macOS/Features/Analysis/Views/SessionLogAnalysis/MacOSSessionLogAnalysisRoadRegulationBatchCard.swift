#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の解析画面右 Inspector「交通規制との照合」内に表示する、通過都道府県の取得・更新案内および進捗バナーです。
struct MacOSSessionLogAnalysisRoadRegulationBatchCard: View {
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

    /// 環境のロケールです。
    @Environment(\.locale) private var locale
    /// ユーザーの動きを減らす設定です。
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion

    /// Inspector 幅に収まるグループ化カードとして案内・進捗・部分失敗・完了を表示します。
    ///
    /// 責務: 一括取得の位相に応じて通過県案内・直列取り込み進捗・再試行・完了通知を描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            switch batchImport.phase {
            case .idle:
                if availability.hasActionablePrefectures {
                    guideSection
                }
            case .fetchingCatalog, .importing, .cancelling:
                progressSection
            case let .partiallyFailed(failedPrefecture, errorKey):
                failureSection(failedPrefecture: failedPrefecture, errorKey: errorKey)
            case let .completed(completedCount):
                if availability.hasActionablePrefectures {
                    guideSection
                } else {
                    completedSection(completedCount: completedCount)
                }
            }
        }
        .padding(DesignSpacingTokens.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentGrouped(cornerRadius: DesignRadiusTokens.md))
        .animation(accessibilityReduceMotion ? nil : .easeInOut(duration: 0.2), value: batchImport.phase)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-road-regulation-batch-card")
    }

    /// 未取得・要更新の通過県一覧と一括開始ボタンを配置する案内セクションです。
    private var guideSection: some View {
        let content = guideResources
        return VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(DesignTypographyTokens.callout.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.warningPeakOrange)
                Text(LocalizedStringKey(content.title))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(LocalizedStringKey(content.message))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            prefectureTags

            Button(action: onStartImport) {
                HStack(spacing: DesignSpacingTokens.xs) {
                    Image(systemName: content.symbolName)
                    Text(LocalizedStringKey(content.action))
                    Text(verbatim: "(\(countText(availability.targetCount)))")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(DesignColorTokens.accentCyan)
            .disabled(!canStartBatchImport)
            .accessibilityIdentifier("macos-analysis-road-regulation-batch-import")
        }
    }

    /// カタログ取得・各県取り込み・中止待機中の進捗セクションです。
    private var progressSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(spacing: DesignSpacingTokens.xs) {
                if let prefecture = batchImport.currentPrefecture {
                    Text(LocalizedStringKey("road_regulation.prefecture.\(prefecture.twoDigitText)"))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                } else {
                    ProgressView()
                        .controlSize(.small)
                    Text(LocalizedStringKey(progressHeaderKey))
                        .font(DesignTypographyTokens.subheadline.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
                Spacer(minLength: 0)
                if batchImport.totalCount > 0 {
                    Text(verbatim: "\(countText(batchImport.currentStepNumber)) / \(countText(batchImport.totalCount))")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }

            if batchImport.currentPrefecture != nil || batchImport.phase == .cancelling {
                ProgressView(value: batchImport.overallProgress, total: 1)
                    .progressViewStyle(.linear)
                    .tint(DesignColorTokens.accentCyan)
                HStack(spacing: DesignSpacingTokens.xs) {
                    Text(LocalizedStringKey(batchImport.currentDetailKey ?? progressHeaderKey))
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Spacer(minLength: 0)
                    Text(batchImport.overallProgress, format: .percent.precision(.fractionLength(0)).locale(locale))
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
                .padding(.top, DesignSpacingTokens.xs)
                .accessibilityIdentifier("macos-analysis-road-regulation-batch-cancel")
            }
        }
    }

    /// 失敗・部分失敗時のエラー表示、完了保持注記、再試行ボタンのセクションです。
    ///
    /// 責務: エラー原因と保持済み県数を示し、残余県の再試行とバナー閉鎖を操作できるようにします。
    /// - Parameters:
    ///   - failedPrefecture: 失敗した県（一覧取得失敗時は `nil`）。
    ///   - errorKey: エラー理由の文言キー。
    private func failureSection(
        failedPrefecture: JapanesePrefectureCode?,
        errorKey: String
    ) -> some View {
        let headingKey = failedPrefecture == nil
            ? "road_regulation.batch.failure.catalog_title"
            : "road_regulation.batch.failure.prefecture_title"
        let retryTitleKey = batchImport.hasPartialSuccess
            ? "road_regulation.batch.failure.retry_remaining"
            : "road_regulation.batch.failure.retry_all"

        return VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            HStack(alignment: .top, spacing: DesignSpacingTokens.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(
                        batchImport.canRetry ? DesignColorTokens.warningPeakOrange : DesignColorTokens.destructiveRed
                    )
                Text(LocalizedStringKey(headingKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let failedPrefecture {
                Text(LocalizedStringKey("road_regulation.prefecture.\(failedPrefecture.twoDigitText)"))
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
                    Text(verbatim: "(\(countText(batchImport.completedCount)) / \(countText(batchImport.totalCount)))")
                        .designNumericFont(DesignTypographyTokens.caption)
                }
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            }

            HStack(spacing: DesignSpacingTokens.xs) {
                if batchImport.canRetry {
                    Button(action: onRetry) {
                        HStack(spacing: DesignSpacingTokens.xs) {
                            Image(systemName: "arrow.clockwise")
                            Text(LocalizedStringKey(retryTitleKey))
                            Text(verbatim: "(\(countText(batchImport.remainingPrefectures.count)))")
                                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .tint(DesignColorTokens.accentCyan)
                    .accessibilityIdentifier("macos-analysis-road-regulation-batch-retry")
                }

                Button("common.close", action: onDismiss)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .accessibilityIdentifier("macos-analysis-road-regulation-batch-dismiss")
            }
            .padding(.top, DesignSpacingTokens.xs)
        }
    }

    /// 取り込み完了通知と閉じるボタンのセクションです。
    ///
    /// 責務: 完了した県数を緑アイコンと共に表示し、通知を閉じる操作を提供します。
    /// - Parameter completedCount: 完了した都道府県数。
    private func completedSection(completedCount: Int) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(DesignColorTokens.connectedGreen)
            Text(LocalizedStringKey("road_regulation.batch.completed.title"))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "(\(countText(completedCount)))")
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            Spacer(minLength: 0)
            Button("common.close", action: onDismiss)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("macos-analysis-road-regulation-batch-dismiss")
        }
    }

    /// Inspector 幅に収まる対象都道府県タグの折り返し並びです。
    private var prefectureTags: some View {
        DesignFlowLayout(horizontalSpacing: DesignSpacingTokens.xs, verticalSpacing: DesignSpacingTokens.xs) {
            ForEach(availability.missingPrefectureCodes, id: \.rawValue) { code in
                prefectureTag(
                    code: code,
                    icon: "arrow.down.circle",
                    statusKey: "road_regulation.status.not_downloaded"
                )
            }
            ForEach(availability.outdatedPrefectureCodes, id: \.rawValue) { code in
                prefectureTag(
                    code: code,
                    icon: "arrow.triangle.2.circlepath",
                    statusKey: "road_regulation.status.update_available"
                )
            }
        }
    }

    /// 対象都道府県 1 県分のコンパクトタグです。
    ///
    /// 責務: 状態アイコンとローカライズ済み県名を表示し、VoiceOver へ未取得／要更新を伝えます。
    /// - Parameters:
    ///   - code: 都道府県コード。
    ///   - icon: 状態を表す SF Symbols 名。
    ///   - statusKey: アクセシビリティ値用の状態キー。
    private func prefectureTag(
        code: JapanesePrefectureCode,
        icon: String,
        statusKey: String
    ) -> some View {
        HStack(spacing: DesignSpacingTokens.xs) {
            Image(systemName: icon)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
            Text(LocalizedStringKey("road_regulation.prefecture.\(code.twoDigitText)"))
                .foregroundStyle(DesignColorTokens.textPrimary)
        }
        .font(DesignTypographyTokens.caption)
        .padding(.horizontal, DesignSpacingTokens.sm)
        .padding(.vertical, 2)
        .background(
            DesignColorTokens.backgroundElevated,
            in: RoundedRectangle(cornerRadius: DesignRadiusTokens.sm, style: DesignRadiusTokens.cornerStyle)
        )
        .overlay {
            RoundedRectangle(cornerRadius: DesignRadiusTokens.sm, style: DesignRadiusTokens.cornerStyle)
                .strokeBorder(DesignColorTokens.separatorSubtle, lineWidth: MacOSRoadRegulationReviewMetrics.borderWidth)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(Text(LocalizedStringKey(statusKey)))
    }

    /// 未取得・要更新の内訳に応じた案内キーとアイコン名の組です。
    private var guideResources: (title: String, message: String, action: String, symbolName: String) {
        if availability.missingCount > 0 && availability.outdatedCount > 0 {
            return (
                "road_regulation.batch.guide.mixed.title",
                "road_regulation.batch.guide.mixed.message",
                "road_regulation.batch.guide.mixed.action",
                "arrow.down.circle.fill"
            )
        }
        if availability.missingCount > 0 {
            return (
                "road_regulation.batch.guide.missing.title",
                "road_regulation.batch.guide.missing.message",
                "road_regulation.batch.guide.missing.action",
                "arrow.down.circle.fill"
            )
        }
        return (
            "road_regulation.batch.guide.outdated.title",
            "road_regulation.batch.guide.outdated.message",
            "road_regulation.batch.guide.outdated.action",
            "arrow.triangle.2.circlepath"
        )
    }

    /// カタログ確認中・中止待機中の見出しキーです。
    private var progressHeaderKey: String {
        batchImport.phase == .cancelling
            ? "road_regulation.batch.progress.cancelling"
            : "road_regulation.batch.progress.fetching_catalog"
    }

    /// 整数を環境ロケールで文字列化します。
    ///
    /// 責務: 件数や進捗番号に現在の環境ロケールを適用します。
    /// - Parameter value: 対象の整数値。
    private func countText(_ value: Int) -> String {
        value.formatted(.number.locale(locale))
    }
}
#endif
