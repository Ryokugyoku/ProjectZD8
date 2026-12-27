#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部位の進み具合・警告・規定の段階締め・番号つきチェックリストです。
struct IOSMaintenanceEditorFastenerChecklistView: View {
    /// アプリ内言語設定から注入される現在のロケールです。
    @Environment(\.locale) private var locale
    /// 入力中の部位です。
    let group: MaintenanceFastenerGroup
    /// 記録に添付済みの写真です。
    let photos: [MaintenancePhoto]
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 進み具合、警告、1本ごとの行を並べます。
    ///
    /// 責務: 部位の状態を `MaintenanceFastenerChecklist.status` で求め、1本ごとの行へ渡します。
    var body: some View {
        let status = MaintenanceFastenerChecklist.status(of: group)
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack {
                Text("maintenance.fastener.checklist").font(DesignTypographyTokens.caption.weight(.semibold))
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
                Text(stepsSummary).font(.caption).foregroundStyle(.secondary)
            }
            warnings(status)
            ForEach(group.installations) { evidence in
                IOSMaintenanceEditorFastenerEvidenceView(group: group, evidence: evidence, photos: photos, editing: editing)
            }
        }
    }

    /// 規定の段階締めを1行にした文字列です。
    private var stepsSummary: String {
        Self.formattedStepsSummary(of: group.specifiedSteps, locale: locale)
    }

    /// 規定の段階締め一覧を指定されたロケールで1行の要約文字列に整形します。
    ///
    /// 責務: 各締め段階のローカライズキーを `locale` で解決しながら `MaintenanceTighteningStepEditing.summaryText` へ委譲します。
    /// - Parameters:
    ///   - steps: 規定の段階締め手順の配列。
    ///   - locale: 適用するロケール。
    /// - Returns: 要約文字列。
    nonisolated static func formattedStepsSummary(
        of steps: [MaintenanceTighteningStep],
        locale: Locale
    ) -> String {
        MaintenanceTighteningStepEditing.summaryText(of: steps) {
            String(localized: LocalizedStringResource(String.LocalizationValue($0), locale: locale))
        }
    }

    /// 回収本数の不足・不一致の警告です。
    ///
    /// 責務: 該当する警告だけをオレンジで見せます。
    /// - Parameter status: 部位の状態。
    /// - Returns: 警告のView。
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
