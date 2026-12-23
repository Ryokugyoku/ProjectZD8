#if os(iOS)
import SwiftUI

/// iPhone 全体解析ハブの未ダウンロードセッション一括取得バナーと進捗・エラー表示カードです。
struct IOSAnalysisHubBatchDownloadBanner: View {
    /// 一括ダウンロードバナーの表示状態です。
    let banner: AnalysisHubPresentation.BatchDownloadBanner
    /// ワークスペース操作の送出クロージャです。
    let send: (AnalysisWorkspaceAction) -> Void

    /// 一括ダウンロードの状態・進捗バー・見積容量・操作ボタン・エラーバナーを描画します。
    ///
    /// 責務: 解析済み件数と一括 DL 開始・中断・再試行導線をローカル表示します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            if banner.mode != .hidden {
                bannerMainContent
            }
            if let failureKey = banner.failureKey {
                failureRow(key: failureKey)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(IOSAnalysisMetrics.cardPadding)
        .designSurface(.contentCard(cornerRadius: IOSAnalysisMetrics.cardCornerRadius))
        .accessibilityIdentifier("ios-analysis-hub-batch-download-banner")
    }

    /// モード別のタイトル・件数・進捗・ボタン群です。
    @ViewBuilder
    private var bannerMainContent: some View {
        headerRow
        Text(LocalizedStringKey(banner.detailKey))
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        progressContent
        actionButtons
    }

    /// アイコン・見出し・解析済み件数ピルのヘッダー行です。
    private var headerRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.sm) {
            Image(systemName: headerSymbolName)
                .foregroundStyle(headerAccentColor)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(banner.titleKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Text(verbatim: "\(banner.analyzedSessionCount)/\(banner.totalSessionCount) (\(banner.syncCoveragePercentText))")
                .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// ダウンロード段階に応じた進捗バー・見積中インジケータ・件数行です。
    @ViewBuilder
    private var progressContent: some View {
        switch banner.mode {
        case .estimating:
            HStack(spacing: DesignSpacingTokens.xs) {
                ProgressView()
                    .controlSize(.small)
                    .tint(DesignColorTokens.accentCyan)
                Text("analysis.hub.batch_download.estimating.title")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        case let .downloading(fraction, completed, total, failed):
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ProgressView(value: min(max(fraction, 0), 1))
                    .tint(DesignColorTokens.accentCyan)
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(verbatim: "\(completed) / \(total)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    if failed > 0 {
                        Text(verbatim: "(\(failed))")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    }
                }
            }
        case .availableToDownload, .partialFailure, .failed:
            if banner.pendingDownloadCount > 0 {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text("analysis.hub.batch_download.pending_label")
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: "\(banner.pendingDownloadCount) · \(banner.formattedEstimatedSize)")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
        case .hidden, .upToDate, .completed:
            EmptyView()
        }
    }

    /// ダウンロード開始・キャンセル・再試行の操作ボタン行です。
    @ViewBuilder
    private var actionButtons: some View {
        if banner.shouldShowDownloadButton || banner.shouldShowCancelButton || banner.shouldShowRetryButton {
            HStack(spacing: DesignSpacingTokens.sm) {
                if banner.shouldShowDownloadButton {
                    Button {
                        send(.batchDownloadRequested)
                    } label: {
                        Label("analysis.hub.batch_download.start_button", systemImage: "icloud.and.arrow.down")
                            .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.accentCyan)
                }
                if banner.shouldShowRetryButton {
                    Button {
                        send(.batchDownloadRequested)
                    } label: {
                        Label("analysis.hub.batch_download.retry_button", systemImage: "arrow.clockwise")
                            .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(DesignColorTokens.warningPeakOrange)
                }
                if banner.shouldShowCancelButton {
                    Button(role: .cancel) {
                        send(.batchDownloadCancelled)
                    } label: {
                        Label("analysis.hub.batch_download.confirm.cancel", systemImage: "xmark")
                            .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    /// 一括ダウンロード失敗時のローカルエラー行です。
    ///
    /// 責務: エラー内容と閉じる操作を表示します。
    private func failureRow(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                send(.batchDownloadErrorDismissed)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .frame(minWidth: IOSAnalysisMetrics.inspectorButtonSize, minHeight: IOSAnalysisMetrics.inspectorButtonSize)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(Text("common.close"))
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.warningPeakOrange.opacity(IOSAnalysisMetrics.badgeBackgroundOpacity),
            in: DesignRadiusTokens.shape(IOSAnalysisMetrics.tileCornerRadius)
        )
    }

    /// バナーモードに応じたアイコン名です。
    private var headerSymbolName: String {
        switch banner.mode {
        case .upToDate, .completed: "checkmark.icloud"
        case .availableToDownload, .estimating: "icloud.and.arrow.down"
        case .downloading: "arrow.down.circle"
        case .partialFailure, .failed: "exclamationmark.icloud"
        case .hidden: "icloud"
        }
    }

    /// バナーモードに応じた強調色です。
    private var headerAccentColor: Color {
        switch banner.mode {
        case .upToDate, .completed: DesignColorTokens.connectedGreen
        case .availableToDownload, .estimating, .downloading: DesignColorTokens.accentCyan
        case .partialFailure, .failed: DesignColorTokens.warningPeakOrange
        case .hidden: DesignColorTokens.textSecondary
        }
    }
}
#endif
