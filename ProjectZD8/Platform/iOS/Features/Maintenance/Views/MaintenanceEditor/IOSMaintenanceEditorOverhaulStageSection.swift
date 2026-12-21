#if os(iOS)
import SwiftUI
import ZD8Domain

/// オーバーホールの5段階のチェックと、次の段階の案内のセクションです。
struct IOSMaintenanceEditorOverhaulStageSection: View {
    /// 入力の読み書きの窓口です。
    let editing: IOSMaintenanceDraftEditing

    /// 進み具合と、段階ごとのチェックを並べます。
    ///
    /// 責務: 段階の完了の入り切りを Action へ接続します。
    var body: some View {
        let checks = editing.draft.overhaulStageChecks
        let summary = MaintenanceOverhaulProgress.summary(of: checks)
        Section("maintenance.section.overhaul_stages") {
            HStack {
                if let next = summary.nextStage {
                    Text("maintenance.overhaul.next")
                    Text(LocalizedStringKey(next.localizationKey)).fontWeight(.semibold)
                } else {
                    Text("maintenance.overhaul.all_done").fontWeight(.semibold)
                }
                Spacer()
                Text("\(summary.completedCount) / \(summary.totalCount)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ForEach(MaintenanceOverhaulStage.allCases, id: \.self) { stage in
                row(stage, completedAt: checks.first { $0.stage == stage }?.completedAt)
            }
        }
    }

    /// 1段階のチェック行です。
    ///
    /// 責務: 完了の印と日時を見せ、押すと入り切りを送ります。
    /// - Parameters:
    ///   - stage: 段階。
    ///   - completedAt: 完了日時。未完了なら nil。
    /// - Returns: 行のView。
    private func row(_ stage: MaintenanceOverhaulStage, completedAt: Date?) -> some View {
        Button { editing.send(.overhaulStageToggled(stage)) } label: {
            HStack {
                Image(systemName: completedAt == nil ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(completedAt == nil ? DesignColorTokens.textSecondary : DesignColorTokens.accentCyan)
                Text(LocalizedStringKey(stage.localizationKey))
                Spacer()
                if let completedAt {
                    Text(completedAt, format: .dateTime.month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: IOSMaintenanceMetrics.checkButtonSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
#endif
