#if os(macOS)
import SwiftUI

/// macOS 全体解析ハブの一括ダウンロード状態・進捗・操作ボタン・エラーを表示するバナーカードです。
struct MacOSAnalysisHubBatchDownloadBanner: View {
    /// 一括ダウンロードバナーの表示状態です。
    let banner: AnalysisHubPresentation.BatchDownloadBanner
    /// 一括ダウンロード見積り・確認アラート要求コールバックです。
    let onRequestDownload: () -> Void
    /// 実行中ダウンロードの中断コールバックです。
    let onCancelDownload: () -> Void
    /// エラーバナーを閉じるコールバックです。
    let onDismissError: () -> Void

    /// 一括ダウンロードの案内・進捗バー・操作ボタン・失敗バナーを描画します。
    ///
    /// 責務: 解析済み件数・同期率・未保持容量見積りと進捗・中断・再試行操作を 1 枚に集約します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            topSummaryRow
            modeProgressSection
            if let failureKey = banner.failureKey {
                failureNoticeRow(key: failureKey)
            }
        }
        .padding(MacOSAnalysisMetrics.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .designSurface(.contentCard(cornerRadius: MacOSAnalysisMetrics.groupedCornerRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-analysis-hub-batch-download-banner")
    }

    /// バナー見出し・同期件数バッジ・操作ボタンを並べる最上段行です。
    private var topSummaryRow: some View {
        HStack(alignment: .center, spacing: DesignSpacingTokens.md) {
            Image(systemName: statusSymbolName)
                .font(DesignTypographyTokens.sectionTitle)
                .foregroundStyle(statusAccentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(LocalizedStringKey(banner.titleKey))
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(LocalizedStringKey(banner.detailKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }

            Spacer(minLength: DesignSpacingTokens.sm)

            coverageCounterView
            actionButtons
        }
    }

    /// 解析済み件数および同期率パーセント表示です。
    private var coverageCounterView: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(verbatim: "\(banner.analyzedSessionCount) / \(banner.totalSessionCount)")
                .designNumericFont(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(verbatim: banner.syncCoveragePercentText)
                .designNumericFont(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
        }
    }

    /// 現在のモードに応じて表示する操作ボタン群です。
    @ViewBuilder
    private var actionButtons: some View {
        if banner.shouldShowDownloadButton {
            Button(action: onRequestDownload) {
                Label(LocalizedStringKey("analysis.hub.batch_download.action.download"), systemImage: "icloud.and.arrow.down")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(DesignColorTokens.accentCyan)
            .accessibilityIdentifier("macos-analysis-hub-batch-download-button")
        }
        if banner.shouldShowRetryButton {
            Button(action: onRequestDownload) {
                Label(LocalizedStringKey("analysis.hub.batch_download.action.retry"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
            .tint(DesignColorTokens.warningPeakOrange)
            .accessibilityIdentifier("macos-analysis-hub-batch-retry-button")
        }
        if banner.shouldShowCancelButton {
            Button(role: .cancel, action: onCancelDownload) {
                Text(LocalizedStringKey("analysis.hub.batch_download.action.cancel"))
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityIdentifier("macos-analysis-hub-batch-cancel-button")
        }
    }

    /// 見積中・ダウンロード中・未保持容量に応じた補足行または進捗バーです。
    @ViewBuilder
    private var modeProgressSection: some View {
        switch banner.mode {
        case .estimating:
            HStack(spacing: DesignSpacingTokens.sm) {
                ProgressView()
                    .controlSize(.small)
                Text(LocalizedStringKey("analysis.hub.batch_download.estimating.title"))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
        case let .downloading(fraction, completed, total, failed):
            VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                ProgressView(value: fraction)
                    .tint(DesignColorTokens.accentCyan)
                HStack(spacing: DesignSpacingTokens.md) {
                    Text(verbatim: "\(completed) / \(total)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    if failed > 0 {
                        Text(verbatim: "(\(failed))")
                            .designNumericFont(DesignTypographyTokens.caption)
                            .foregroundStyle(DesignColorTokens.warningPeakOrange)
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: banner.formattedEstimatedSize)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textTertiary)
                }
            }
        default:
            if banner.pendingDownloadCount > 0 {
                HStack(spacing: DesignSpacingTokens.sm) {
                    Text(LocalizedStringKey("analysis.hub.batch_download.pending_summary"))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                    Text(verbatim: "\(banner.pendingDownloadCount) (\(banner.formattedEstimatedSize))")
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                }
            }
        }
    }

    /// 一括ダウンロード失敗時のローカルエラー通知行です。
    ///
    /// 責務: 画面全体を占有せずバナー内で失敗メッセージと閉じる操作を提供します。
    private func failureNoticeRow(key: String) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(key))
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.destructiveRed)
            Spacer(minLength: 0)
            Button(action: onDismissError) {
                Image(systemName: "xmark")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(LocalizedStringKey("common.close")))
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.destructiveRed.opacity(0.10),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
    }

    /// モードに応じた SF Symbol アイコン名です。
    private var statusSymbolName: String {
        switch banner.mode {
        case .upToDate, .completed: "checkmark.icloud"
        case .availableToDownload: "icloud.and.arrow.down"
        case .estimating, .downloading: "arrow.triangle.2.circlepath.icloud"
        case .partialFailure, .failed: "exclamationmark.icloud"
        case .hidden: "icloud"
        }
    }

    /// モードに応じたステータス強調色です。
    private var statusAccentColor: Color {
        switch banner.mode {
        case .upToDate, .completed: DesignColorTokens.connectedGreen
        case .availableToDownload, .estimating, .downloading: DesignColorTokens.accentCyan
        case .partialFailure: DesignColorTokens.warningPeakOrange
        case .failed: DesignColorTokens.destructiveRed
        case .hidden: DesignColorTokens.textSecondary
        }
    }
}
#endif
