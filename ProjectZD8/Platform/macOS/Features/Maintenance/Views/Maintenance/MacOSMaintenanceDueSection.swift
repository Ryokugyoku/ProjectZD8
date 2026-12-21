#if os(macOS)
import SwiftUI
import ZD8Domain

/// メンテナンス状況です。部品ごとの前回からの経過と次回目安をカードで並べ、押すと部品別履歴を開きます。
struct MacOSMaintenanceDueSection: View {
    /// 急ぐ順の状況です。
    let statuses: [MaintenanceDueStatus]
    /// 部品名を引くカタログです。
    let catalog: MaintenanceCatalog
    /// 部品が押された時の処理です。
    let onSelect: (MaintenanceCatalogPartID) -> Void

    /// 見出しと状況の行を並べます。
    ///
    /// 責務: 状況が 1 件もなければ何も描画しません。
    @ViewBuilder
    var body: some View {
        if !statuses.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                Text("maintenance.due.title")
                    .font(DesignTypographyTokens.footnote.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .padding(.horizontal, DesignSpacingTokens.xs)
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220), spacing: DesignSpacingTokens.sm)],
                    spacing: DesignSpacingTokens.sm
                ) {
                    ForEach(statuses, id: \.partID) { status in
                        row(status)
                    }
                }
            }
        }
    }

    /// 状況 1 件のカード行です。
    private func row(_ status: MaintenanceDueStatus) -> some View {
        Button { onSelect(status.partID) } label: {
            HStack(spacing: DesignSpacingTokens.sm) {
                Image(systemName: status.level.macOSSymbolName)
                    .foregroundStyle(status.level.macOSColor)
                VStack(alignment: .leading, spacing: 2) {
                    partName(status.partID)
                        .font(DesignTypographyTokens.callout.weight(.medium))
                        .foregroundStyle(DesignColorTokens.textPrimary)
                        .lineLimit(1)
                    remaining(status)
                        .designNumericFont(DesignTypographyTokens.caption)
                        .foregroundStyle(status.level.macOSColor)
                }
                Spacer(minLength: DesignSpacingTokens.xs)
                Image(systemName: "chevron.right")
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textTertiary)
            }
            .padding(DesignSpacingTokens.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .designSurface(.contentCard(cornerRadius: DesignRadiusTokens.md))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 部品名です。カタログにない部品は ID をそのまま出します。
    @ViewBuilder
    private func partName(_ id: MaintenanceCatalogPartID) -> some View {
        if let part = catalog.part(for: id) {
            Text(LocalizedStringKey(part.localizationKey))
        } else {
            Text(id.rawValue)
        }
    }

    /// 残り距離と残り日数です。超過は文言の側で表します。
    private func remaining(_ status: MaintenanceDueStatus) -> some View {
        HStack(spacing: DesignSpacingTokens.sm) {
            if let distance = MaintenanceDueRemainingDescription.distance(for: status) {
                MacOSMaintenanceDueRemainingLabel(remaining: distance)
            }
            if let days = MaintenanceDueRemainingDescription.days(for: status) {
                MacOSMaintenanceDueRemainingLabel(remaining: days)
            }
        }
    }
}
#endif
