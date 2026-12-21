#if os(iOS)
import SwiftUI
import ZD8Domain

/// iOSの交通規制データの管理画面で、都道府県1行の状態・版の詳細・進み具合・失敗・操作を描画します。
///
/// 出すボタンとその可否・文言キーは `RoadRegulationPrefectureRowContent` が、値の文言は
/// `RoadRegulationSettingsTextFormatter` が決め、この型は描画と操作の通知だけを行います。
struct IOSRoadRegulationDataPrefectureRow: View {
    /// 行に出す内容です。
    let content: RoadRegulationPrefectureRowContent
    /// 値を差し込む文言を作る型です。
    let formatter: RoadRegulationSettingsTextFormatter
    /// 取得・更新が押されたことを通知するクロージャです。
    let download: () -> Void
    /// 削除が押されたことを通知するクロージャです(確認は画面ルートが出します)。
    let remove: () -> Void
    /// 中止が押されたことを通知するクロージャです。
    let cancel: () -> Void

    /// 見出し・詳細・進み具合・失敗・操作を縦に並べた行を提供します。
    ///
    /// 責務: 行の内容が示す要素だけを Design System トークンに沿って描画します。
    var body: some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationDataMetrics.rowSpacing) {
            titleRow
            if let dataset = content.dataset {
                details(dataset)
            }
            if let phaseKey = content.phaseKey {
                progress(phaseKey: phaseKey)
            }
            if let failureKey = content.failureKey {
                failure(key: failureKey)
            }
            buttons
        }
        .padding(.vertical, IOSRoadRegulationDataMetrics.rowVerticalPadding)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ios-road-regulation-row-\(content.id)")
    }

    /// 都道府県名と意味色付き状態のバッジを並べた見出しです。
    private var titleRow: some View {
        let badgeStyle = IOSRoadRegulationStatusBadgeStyle.style(for: content)
        return HStack(spacing: IOSRoadRegulationDataMetrics.rowTitleSpacing) {
            Text(LocalizedStringKey(content.nameKey))
                .font(DesignTypographyTokens.cardTitle)
                .foregroundStyle(DesignColorTokens.textPrimary)
            Spacer(minLength: 0)
            Label(LocalizedStringKey(content.statusKey), systemImage: badgeStyle.systemImage)
                .font(DesignTypographyTokens.caption.weight(.semibold))
                .foregroundStyle(badgeStyle.color)
                .padding(.horizontal, IOSRoadRegulationDataMetrics.badgeHorizontalPadding)
                .padding(.vertical, IOSRoadRegulationDataMetrics.badgeVerticalPadding)
                .background(
                    badgeStyle.color.opacity(IOSRoadRegulationDataMetrics.badgeFillOpacity),
                    in: Capsule()
                )
        }
    }

    /// 取得・更新・削除・中止のボタンです。
    private var buttons: some View {
        HStack(spacing: IOSRoadRegulationDataMetrics.buttonSpacing) {
            if content.showsDownload {
                Button(action: download) {
                    Label(
                        LocalizedStringKey(content.downloadButtonKey),
                        systemImage: content.dataset == nil ? "arrow.down.circle" : "arrow.triangle.2.circlepath"
                    )
                }
                .tint(DesignColorTokens.accentCyan)
                .disabled(!content.canStartDownload)
                .accessibilityIdentifier("ios-road-regulation-download-\(content.id)")
            }
            if content.showsRemove {
                Button(role: .destructive, action: remove) {
                    Label("road_regulation.data.remove", systemImage: "trash")
                }
                .tint(DesignColorTokens.destructiveRed)
                .disabled(!content.canRemove)
                .accessibilityIdentifier("ios-road-regulation-remove-\(content.id)")
            }
            if content.showsCancel {
                Button(action: cancel) {
                    Label("road_regulation.data.cancel", systemImage: "xmark.circle.fill")
                }
                .tint(DesignColorTokens.warningPeakOrange)
                .accessibilityIdentifier("ios-road-regulation-cancel-\(content.id)")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    /// 版の基準月・件数・捨てた件数・取得日を並べた詳細を作ります。
    ///
    /// 責務: 版の値を等幅数字付きの補助文字で縦に並べます。
    /// - Parameter dataset: 有効な版。
    /// - Returns: 版の詳細。
    private func details(_ dataset: RoadRegulationDataset) -> some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationDataMetrics.detailSpacing) {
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
    /// 責務: 進み具合が分かれば割合の棒と百分率を、分からなければ進行中の棒を、段階の文言と並べます。
    /// - Parameter phaseKey: 段階の文言キー。
    /// - Returns: 進み具合の表示。
    private func progress(phaseKey: String) -> some View {
        VStack(alignment: .leading, spacing: IOSRoadRegulationDataMetrics.progressSpacing) {
            if let fraction = content.progressFraction {
                ProgressView(value: fraction)
                    .tint(DesignColorTokens.accentCyan)
                HStack {
                    Text(LocalizedStringKey(phaseKey))
                    Spacer(minLength: 0)
                    Text(verbatim: formatter.progressPercentText(fraction))
                        .designNumericFont(DesignTypographyTokens.caption.weight(.semibold))
                }
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.textSecondary)
            } else {
                HStack(spacing: DesignSpacingTokens.sm) {
                    ProgressView()
                        .tint(DesignColorTokens.accentCyan)
                        .controlSize(.small)
                    Text(LocalizedStringKey(phaseKey))
                        .font(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
        }
        .padding(DesignSpacingTokens.sm)
        .background(
            DesignColorTokens.accentCyan.opacity(0.08),
            in: DesignRadiusTokens.shape(DesignRadiusTokens.standard)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("ios-road-regulation-progress-\(content.id)")
    }

    /// 最後の失敗の1行を作ります。アイコンをレッドまたはオレンジで強調します。
    ///
    /// 責務: 失敗の文言キーを `LocalizedStringKey` へ変換し、注意の印と並べます。
    /// - Parameter key: 失敗の文言キー。
    /// - Returns: 失敗の1行。
    private func failure(key: String) -> some View {
        Label {
            Text(LocalizedStringKey(key))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(DesignColorTokens.destructiveRed)
        }
        .font(DesignTypographyTokens.caption)
        .accessibilityIdentifier("ios-road-regulation-failure-\(content.id)")
    }
}
#endif
