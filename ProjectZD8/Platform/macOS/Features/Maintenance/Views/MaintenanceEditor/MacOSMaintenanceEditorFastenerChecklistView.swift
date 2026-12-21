#if os(macOS)
import SwiftUI
import ZD8Domain

/// 部位の進み具合・警告・規定の段階締め・番号つきチェックリストです。
struct MacOSMaintenanceEditorFastenerChecklistView: View {
    /// 編集する部位です。
    let group: MaintenanceFastenerGroup
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 進み具合、警告、1 本ごとの行を並べます。
    ///
    /// 責務: 部位の状態を `MaintenanceFastenerChecklist.status` で求め、1 本ごとの行へ渡します。
    var body: some View {
        let status = MaintenanceFastenerChecklist.status(of: group)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text("maintenance.fastener.checklist")
                    .font(DesignTypographyTokens.caption.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                Spacer()
                Text("\(status.checked) / \(status.total)")
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(status.isComplete ? DesignColorTokens.accentCyan : DesignColorTokens.textSecondary)
            }
            if status.total > 0 {
                ProgressView(value: Double(status.checked), total: Double(status.total))
                    .tint(DesignColorTokens.accentCyan)
            }
            if !group.specifiedSteps.isEmpty {
                Text(stepsSummary)
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            warnings(status)
            ForEach(group.installations) { evidence in
                MacOSMaintenanceEditorFastenerEvidenceRow(
                    group: group,
                    evidence: evidence,
                    photos: photos,
                    send: send
                )
            }
        }
    }

    /// 規定の段階締めを1行にした文字列です。
    private var stepsSummary: String {
        MaintenanceTighteningStepEditing.summaryText(of: group.specifiedSteps) { String(localized: String.LocalizationValue($0)) }
    }

    /// 回収本数の不足・不一致の警告です。
    ///
    /// 責務: 該当する警告だけをオレンジで見せます。
    @ViewBuilder
    private func warnings(_ status: MaintenanceFastenerGroupStatus) -> some View {
        if status.removalShortage {
            Label("maintenance.fastener.warning.removal_shortage", systemImage: "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
        if status.countMismatch {
            Label("maintenance.fastener.warning.count_mismatch", systemImage: "exclamationmark.triangle.fill")
                .font(DesignTypographyTokens.caption)
                .foregroundStyle(DesignColorTokens.warningPeakOrange)
        }
    }
}
#endif
