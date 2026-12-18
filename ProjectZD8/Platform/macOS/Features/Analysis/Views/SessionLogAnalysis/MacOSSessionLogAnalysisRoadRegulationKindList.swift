#if os(macOS)
import SwiftUI

/// macOS の「交通規制との照合」で、1 種類の規制の見出しと行の並びを描きます。
struct MacOSSessionLogAnalysisRoadRegulationKindList: View {
    /// 表示する 1 種類の一覧です。
    let section: SessionRoadRegulationReviewSection
    /// 選ばれている行の番号です。無ければ `nil`。
    let selectedRowID: Int?
    /// 行を選んだことを送出します。
    let onSelectRow: (SessionRoadRegulationReviewRow) -> Void
    /// 環境のロケールです。
    @Environment(\.locale) private var locale

    /// 見出しと、行（無ければ空の案内）を縦に並べます。
    ///
    /// 責務: 種類名と絞り込み前の件数を見出しにし、行を `LazyVStack` で描くか、行が無い時は空の案内を描きます。
    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
            HStack(spacing: DesignSpacingTokens.xs) {
                Text(LocalizedStringKey(section.titleKey))
                    .font(DesignTypographyTokens.subheadline.weight(.semibold))
                    .foregroundStyle(DesignColorTokens.textPrimary)
                Text(section.totalCount, format: .number.locale(locale))
                    .designNumericFont(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
            }
            .accessibilityElement(children: .combine)

            if let emptyMessageKey = section.emptyMessageKey {
                Text(LocalizedStringKey(emptyMessageKey))
                    .font(DesignTypographyTokens.caption)
                    .foregroundStyle(DesignColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVStack(alignment: .leading, spacing: DesignSpacingTokens.sm) {
                    ForEach(section.rows) { row in
                        MacOSSessionLogAnalysisRoadRegulationRow(
                            row: row,
                            isSelected: row.id == selectedRowID,
                            onSelect: onSelectRow
                        )
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
