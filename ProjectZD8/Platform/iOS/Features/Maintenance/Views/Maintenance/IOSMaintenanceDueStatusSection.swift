#if os(iOS)
import SwiftUI
import ZD8Domain

/// 部品ごとのメンテナンス状況をハイライトカードとグループ化リストで表示します。
struct IOSMaintenanceDueStatusSection: View {
    /// 急ぐ順に並んだ状況です。
    let statuses: [MaintenanceDueStatus]
    /// 部品の表示名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 部品の行を押した時に、その部品を渡す処理です。
    let onSelect: (MaintenanceCatalogPartID) -> Void

    /// 状況がある時だけ、緊急アラートカードと部品別リストを描画します。
    ///
    /// 責務: 交換期限が近い/超過の部品を視覚的に強調し、各部品の履歴へ遷移させます。
    @ViewBuilder
    var body: some View {
        if !statuses.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.md) {
                if let urgent = MaintenancePresentationContent.urgentDueStatus(in: statuses),
                   urgent.level != .ok {
                    urgentAlertCard(urgent)
                }
                dueListCard
            }
        }
    }

    /// 最も緊急度の高い部品を警告色とプログレスバーで強調するカードです。
    private func urgentAlertCard(_ status: MaintenanceDueStatus) -> some View {
        let shape = DesignRadiusTokens.shape(DesignRadiusTokens.lg)
        let accent = status.level.color
        let progress = MaintenancePresentationContent.dueProgressFraction(for: status, catalog: catalog)
        return Button { onSelect(status.partID) } label: {
            HStack(alignment: .top, spacing: DesignSpacingTokens.md) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(DesignTypographyTokens.cardTitle)
                    .foregroundStyle(accent)
                    .frame(width: 36, height: 36)
                    .background(accent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: DesignSpacingTokens.xs) {
                    partName(for: status.partID)
                        .font(DesignTypographyTokens.cardTitle)
                        .foregroundStyle(DesignColorTokens.textPrimary)
                    urgentSubtitle(for: status)
                        .designNumericFont(DesignTypographyTokens.subheadline)
                        .foregroundStyle(accent)
                    if let progress {
                        ProgressView(value: progress)
                            .tint(accent)
                            .padding(.top, DesignSpacingTokens.xs)
                    }
                    HStack {
                        Spacer()
                        Label("maintenance.due.check_history", systemImage: "chevron.right")
                            .labelStyle(.titleAndIcon)
                            .font(DesignTypographyTokens.footnote.weight(.semibold))
                            .foregroundStyle(DesignColorTokens.accentCyan)
                    }
                    .padding(.top, DesignSpacingTokens.xs)
                }
            }
            .padding(DesignSpacingTokens.lg)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DesignColorTokens.backgroundElevated, in: shape)
            .overlay {
                shape.strokeBorder(accent.opacity(0.45), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
    }

    /// 全部品の交換期限一覧カードです。
    private var dueListCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            Text("maintenance.due.title")
                .font(DesignTypographyTokens.footnote.weight(.semibold))
                .foregroundStyle(DesignColorTokens.textSecondary)
                .padding(.horizontal, DesignSpacingTokens.xs)
            VStack(spacing: 0) {
                ForEach(Array(statuses.enumerated()), id: \.element.partID) { index, status in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignColorTokens.separator)
                            .frame(height: 1)
                    }
                    IOSMaintenanceDueStatusRow(
                        status: status,
                        partLocalizationKey: catalog.part(for: status.partID)?.localizationKey,
                        onSelect: { onSelect(status.partID) }
                    )
                }
            }
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.lg))
        }
    }

    /// 部品名テキストを返します。
    @ViewBuilder
    private func partName(for partID: MaintenanceCatalogPartID) -> some View {
        if let key = catalog.part(for: partID)?.localizationKey {
            Text(LocalizedStringKey(key))
        } else {
            Text(partID.rawValue)
        }
    }

    /// 緊急カード内の残り距離・日数説明です。
    @ViewBuilder
    private func urgentSubtitle(for status: MaintenanceDueStatus) -> some View {
        if let distance = MaintenanceDueRemainingDescription.distance(for: status) {
            IOSMaintenanceDueRemainingLabel(remaining: distance)
        } else if let days = MaintenanceDueRemainingDescription.days(for: status) {
            IOSMaintenanceDueRemainingLabel(remaining: days)
        } else {
            Text(LocalizedStringKey(status.level.localizationKey))
        }
    }
}
#endif
