#if os(macOS)
import SwiftUI
import ZD8Domain

/// オーバーホールの5段階のチェックと、次の段階の案内の区画です。
struct MacOSMaintenanceEditorOverhaulStageSection: View {
    /// 現在の未保存入力です。
    let draft: MaintenanceEditorDraft
    /// 操作を Maintenance へ通知する処理です。
    let send: (MaintenanceAction) -> Void

    /// 進み具合と、段階ごとのチェックを並べます。
    ///
    /// 責務: 段階の完了の入り切りを Action へ接続します。
    var body: some View {
        let summary = MaintenanceOverhaulProgress.summary(of: draft.overhaulStageChecks)
        GroupBox("maintenance.section.overhaul_stages") {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                HStack {
                    if let next = summary.nextStage {
                        Text("maintenance.overhaul.next")
                        Text(LocalizedStringKey(next.localizationKey)).fontWeight(.semibold)
                    } else {
                        Text("maintenance.overhaul.all_done").fontWeight(.semibold)
                    }
                    Spacer()
                    Text("\(summary.completedCount) / \(summary.totalCount)")
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
                ForEach(MaintenanceOverhaulStage.allCases, id: \.self) { stage in
                    row(stage, completedAt: draft.overhaulStageChecks.first { $0.stage == stage }?.completedAt)
                }
            }
            .padding(DesignSpacingTokens.md)
        }
    }

    /// 1 段階のチェック行です。
    ///
    /// 責務: 完了の印と日時を見せ、押すと入り切りを送ります。
    private func row(_ stage: MaintenanceOverhaulStage, completedAt: Date?) -> some View {
        Button { send(.overhaulStageToggled(stage)) } label: {
            HStack {
                Image(systemName: completedAt == nil ? "circle" : "checkmark.circle.fill")
                    .foregroundStyle(completedAt == nil ? DesignColorTokens.textSecondary : DesignColorTokens.accentCyan)
                Text(LocalizedStringKey(stage.localizationKey))
                Spacer()
                if let completedAt {
                    Text(completedAt, format: .dateTime.year().month().day().hour().minute())
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(DesignColorTokens.textSecondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
#endif
