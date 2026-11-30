#if os(macOS)
import SwiftUI

/// オーバーホールの5段階のチェックと、次の段階の案内の区画です。
struct MacOSMaintenanceEditorOverhaulStageSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作をMaintenanceへ通知する処理です。
    let send: (MaintenanceAction) -> Void
    /// 寸法です。
    let metrics: MacOSMaintenanceMetrics

    /// 進み具合と、段階ごとのチェックを並べます。
    ///
    /// 責務: 段階の完了の入り切りを Action へ接続します。
    var body: some View {
        let summary = MaintenanceOverhaulProgress.summary(of: draft.overhaulStageChecks)
        GroupBox("maintenance.section.overhaul_stages") {
            VStack(alignment: .leading, spacing: 8 * metrics.scale) {
                HStack {
                    if let next = summary.nextStage {
                        Text("maintenance.overhaul.next")
                        Text(LocalizedStringKey(next.localizationKey)).fontWeight(.semibold)
                    } else {
                        Text("maintenance.overhaul.all_done").fontWeight(.semibold)
                    }
                    Spacer()
                    Text("\(summary.completedCount) / \(summary.totalCount)").monospacedDigit().foregroundStyle(.secondary)
                }
                ForEach(MaintenanceOverhaulStage.allCases, id: \.self) { stage in
                    row(stage, completedAt: draft.overhaulStageChecks.first { $0.stage == stage }?.completedAt)
                }
            }
            .padding(12 * metrics.scale)
        }
    }

    /// 1段階のチェック行です。
    ///
    /// 責務: 完了の印と日時を見せ、押すと入り切りを送ります。
    private func row(_ stage: MaintenanceOverhaulStage, completedAt: Date?) -> some View {
        Button { send(.overhaulStageToggled(stage)) } label: {
            HStack {
                Image(systemName: completedAt == nil ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(completedAt == nil ? Color.secondary : Color.cyan)
                Text(LocalizedStringKey(stage.localizationKey))
                Spacer()
                if let completedAt {
                    Text(completedAt, format: .dateTime.year().month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
#endif
