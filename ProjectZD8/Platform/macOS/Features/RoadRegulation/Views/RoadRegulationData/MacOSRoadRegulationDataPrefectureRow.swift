#if os(macOS)
import SwiftUI
import ZD8Domain

/// macOS の交通規制データの管理画面で、都道府県 1 行の状態・版の詳細・進み具合・失敗・操作を描画します。
///
/// 出すボタンとその可否・文言キーは `RoadRegulationPrefectureRowContent` が、値の文言は
/// `RoadRegulationSettingsTextFormatter` が決め、この型は描画と操作の通知だけを行います。
struct MacOSRoadRegulationDataPrefectureRow: View {
    /// 行に出す内容です。
    let content: RoadRegulationPrefectureRowContent
    /// 値を差し込む文言を作る型です。
    let formatter: RoadRegulationSettingsTextFormatter
    /// 取得・更新が押されたことを通知するクロージャです。
    let download: () -> Void
    /// 削除が押されたことを通知するクロージャです（確認は画面ルートが出します）。
    let remove: () -> Void
    /// 中止が押されたことを通知するクロージャです。
    let cancel: () -> Void

    /// 見出しと操作を横に、詳細・進み具合・失敗をその下に並べた行を提供します。
    ///
    /// 責務: 行の内容が示す要素だけを順に描画し、件数や日付・進捗率へ等幅数字を適用します。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.sm) {
                titleRow
                Spacer(minLength: 0)
                buttons
            }
            if let dataset = content.dataset {
                details(dataset)
            }
            if let phaseKey = content.phaseKey {
                progress(phaseKey: phaseKey)
            }
            if let failureKey = content.failureKey {
                failure(key: failureKey)
            }
        }
        .padding(.vertical, DesignSpacingTokens.xs)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("macos-road-regulation-row-\(content.id)")
    }

    /// 都道府県名と状態のバッジを並べた見出しです。
    private var titleRow: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            Text(LocalizedStringKey(content.nameKey))
                .font(DesignTypographyTokens.subheadline.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textPrimary)
            Text(LocalizedStringKey(content.statusKey))
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(statusBadgeColor)
                .padding(.horizontal, DesignSpacingTokens.sm)
                .padding(.vertical, 2)
                .background(
                    statusBadgeColor.opacity(0.12),
                    in: Capsule(style: DesignRadiusTokens.cornerStyle)
                )
        }
    }

    /// 状態の文言キーに応じたバッジ色です。
    private var statusBadgeColor: Color {
        if content.showsCancel || content.statusKey == "road_regulation.status.downloaded" {
            return DesignColorTokens.accentCyan
        }
        if content.statusKey == "road_regulation.status.update_available"
            || content.statusKey == "road_regulation.status.failed_keeps_previous" {
            return DesignColorTokens.warningPeakOrange
        }
        return DesignColorTokens.textSecondary
    }

    /// 取得・更新・削除・中止のボタンです。
    private var buttons: some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if content.showsDownload {
                Button(LocalizedStringKey(content.downloadButtonKey), action: download)
                    .tint(DesignColorTokens.accentCyan)
                    .disabled(!content.canStartDownload)
                    .accessibilityIdentifier("macos-road-regulation-download-\(content.id)")
            }
            if content.showsRemove {
                Button("road_regulation.data.remove", role: .destructive, action: remove)
                    .tint(DesignColorTokens.destructiveRed)
                    .disabled(!content.canRemove)
                    .accessibilityIdentifier("macos-road-regulation-remove-\(content.id)")
            }
            if content.showsCancel {
                Button("road_regulation.data.cancel", action: cancel)
                    .accessibilityIdentifier("macos-road-regulation-cancel-\(content.id)")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    /// 版の基準月・件数・捨てた件数・取得日を並べた詳細を作ります。
    ///
    /// 責務: 取得済みデータセットの基準月・件数・除外件数・取得日時を等幅数字で横並びに描画します。
    private func details(_ dataset: RoadRegulationDataset) -> some View {
        HStack(spacing: DesignSpacingTokens.md) {
            Text(verbatim: formatter.dataMonthLine(dataset))
            Text(verbatim: formatter.regulationCountLine(dataset))
            Text(verbatim: formatter.rejectedCountLine(dataset))
            Text(verbatim: formatter.downloadedAtLine(dataset))
        }
        .designNumericFont(DesignTypographyTokens.caption)
        .foregroundStyle(DesignColorTokens.textSecondary)
    }

    /// 取り込みの段階と進み具合を作ります。
    ///
    /// 責務: 取得・取り込みの進捗バーと段階名および進捗率を表示します。
    private func progress(phaseKey: String) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
            if let fraction = content.progressFraction {
                ProgressView(value: fraction)
                    .tint(DesignColorTokens.accentCyan)
            } else {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(DesignColorTokens.accentCyan)
            }
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(phaseKey))
                if let fraction = content.progressFraction {
                    Text(verbatim: formatter.progressPercentText(fraction))
                        .designNumericFont(DesignTypographyTokens.caption)
                }
            }
            .font(DesignTypographyTokens.caption)
            .foregroundStyle(DesignColorTokens.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("macos-road-regulation-progress-\(content.id)")
    }

    /// 最後の失敗の 1 行を作ります。アイコンだけをオレンジで強調します。
    ///
    /// 責務: 警告アイコンと失敗理由文言を 1 行の補足表示として構築します。
    private func failure(key: String) -> some View {
        Label {
            Text(LocalizedStringKey(key))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
        .font(DesignTypographyTokens.caption)
        .accessibilityIdentifier("macos-road-regulation-failure-\(content.id)")
    }
}
#endif
