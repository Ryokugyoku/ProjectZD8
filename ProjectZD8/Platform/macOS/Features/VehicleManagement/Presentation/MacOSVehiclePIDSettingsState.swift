#if os(macOS)
import Foundation
import ZD8Domain

/// macOS PID 設定シートのカテゴリサイドバー選択・件数集計を扱う SwiftUI 非依存の純粋状態です。
enum MacOSVehiclePIDSettingsState {
    /// サイドバーに表示する 1 カテゴリ分の概要項目です。
    struct SidebarItem: Equatable, Identifiable, Sendable {
        /// PID 設定カテゴリ識別子です（5 系統およびその他・未分類）。
        let id: VehiclePIDSettingsCategory
        /// 表示名ローカライズキーです。
        var titleKey: String { id.titleKey }
        /// 現在の絞り込み条件・検索語に一致するエントリ件数です。
        let entryCount: Int
        /// 一致エントリのうち収集が有効な件数です。
        let enabledEntryCount: Int
    }

    /// 全 6 カテゴリのサイドバー概要一覧を構築します。
    ///
    /// 責務: `VehiclePIDSettingsCategory.allCases` の固定順序（5 系統 → `.other`）で各カテゴリの一致エントリ数と有効件数を集計します。
    /// - Parameter sections: `includeEmptyCategories: true` で構築された全カテゴリセクション配列。
    /// - Returns: 5 系統およびその他・未分類順のサイドバー表示項目配列。
    static func sidebarItems(from sections: [VehiclePIDCategorySection]) -> [SidebarItem] {
        let sectionByCategory = Dictionary(uniqueKeysWithValues: sections.map { ($0.id, $0) })
        return VehiclePIDSettingsCategory.allCases.map { category in
            let entries = sectionByCategory[category]?.entries ?? []
            let enabledCount = entries.filter(isEntryEnabled).count
            return SidebarItem(
                id: category,
                entryCount: entries.count,
                enabledEntryCount: enabledCount
            )
        }
    }

    /// 現在選択中のカテゴリを維持するか、空になった場合は最初の非空カテゴリへ補正します。
    ///
    /// 責務: 検索や状態フィルタの切替で選択中カテゴリが 0 件になった際も他カテゴリ（`.other` 含む）に候補があれば自動で焦点を移し、全 6 カテゴリ空なら現在選択を維持します。
    /// - Parameters:
    ///   - current: 現在選択中の PID 設定カテゴリ。
    ///   - sections: 現在の全 6 カテゴリセクション一覧。
    /// - Returns: 右側一覧に表示すべきカテゴリ。
    static func resolvedSelectedCategory(
        current: VehiclePIDSettingsCategory,
        in sections: [VehiclePIDCategorySection]
    ) -> VehiclePIDSettingsCategory {
        if let currentSection = sections.first(where: { $0.id == current }),
           !currentSection.entries.isEmpty {
            return current
        }
        if let firstNonEmpty = sections.first(where: { !$0.entries.isEmpty }) {
            return firstNonEmpty.id
        }
        return current
    }

    /// 指定カテゴリの表示エントリ配列を返します。
    ///
    /// 責務: 選択中カテゴリに属するエントリを安全に取り出します。
    /// - Parameters:
    ///   - category: 選択中カテゴリ。
    ///   - sections: 現在の全 6 カテゴリセクション一覧。
    /// - Returns: 当該カテゴリの表示エントリ配列。
    static func entries(
        for category: VehiclePIDSettingsCategory,
        in sections: [VehiclePIDCategorySection]
    ) -> [VehiclePIDSelectionEntry] {
        sections.first(where: { $0.id == category })?.entries ?? []
    }

    /// 全セクションを通じて表示エントリが 1 件も存在しないかを返します。
    ///
    /// 責務: 全体空状態と単一カテゴリ空状態を判定します。
    /// - Parameter sections: 現在の全 6 カテゴリセクション一覧。
    /// - Returns: 全カテゴリの合計エントリ数が 0 件の場合は `true`。
    static func hasNoMatchingEntries(in sections: [VehiclePIDCategorySection]) -> Bool {
        sections.allSatisfy(\.entries.isEmpty)
    }

    /// 1 件の表示エントリが収集有効状態かを判定します。
    ///
    /// 責務: 単独項目と重複グループで一貫して有効状態を判定します。
    private static func isEntryEnabled(_ entry: VehiclePIDSelectionEntry) -> Bool {
        switch entry {
        case let .canonicalGroup(group): group.isEnabled
        case let .single(item): item.isEnabled
        }
    }
}
#endif
