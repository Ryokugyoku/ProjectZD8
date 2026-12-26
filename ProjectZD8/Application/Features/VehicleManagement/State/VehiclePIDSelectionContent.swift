import Foundation
import ZD8Domain

/// iOS / macOS 共通で PID 設定画面の 5 系統グループ化・重複解決・負荷算出・検索整形を担う SwiftUI 非依存の純粋ロジックです。
enum VehiclePIDSelectionContent {
    /// 収集状態による絞り込み条件です。
    enum FilterOption: String, CaseIterable, Identifiable, Sendable {
        /// 全対応 PID を表示します。
        case all
        /// 収集中の PID のみを表示します。
        case enabled
        /// 一時停止中の PID のみを表示します。
        case disabled

        /// Picker 用の安定識別子です。
        var id: String { rawValue }

        /// 選択肢タイトルのローカライズキーです。
        var titleKey: String {
            switch self {
            case .all: "garage.pid_settings.filter.all"
            case .enabled: "garage.pid_settings.filter.enabled"
            case .disabled: "garage.pid_settings.filter.disabled"
            }
        }

        /// 指定した PID 選択項目が条件に一致するかを判定します。
        ///
        /// 責務: 収集 ON/OFF の状態を選択中の絞り込み条件で評価します。
        /// - Parameter item: 評価対象の PID 選択項目。
        /// - Returns: 表示対象に含める場合は `true`。
        func matches(_ item: VehiclePIDSelectionItem) -> Bool {
            switch self {
            case .all: true
            case .enabled: item.isEnabled
            case .disabled: !item.isEnabled
            }
        }
    }

    /// 収集有効な対応 PID 件数を数えます。
    ///
    /// 責務: サマリー見出し用の有効件数を算出します。
    /// - Parameter items: 対応 PID 一覧。
    /// - Returns: 収集が有効な項目数。
    static func enabledCount(in items: [VehiclePIDSelectionItem]) -> Int {
        items.lazy.filter(\.isEnabled).count
    }

    /// 上部負荷インジケータ用の実数サマリーを算出します。
    ///
    /// 責務: 重複解決前に実験的PIDの収集許可を反映して除外した上で、実効有効件数・`.high` 件数・実験件数を算出します。
    /// - Parameters:
    ///   - items: 車両の対応 PID 項目一覧。
    ///   - preferences: 車両に保存された `canonicalMetricKey` ごとの採用元辞書。
    ///   - collectsExperimentalPIDs: `.experimental` 項目を収集・負荷算出に含めるかどうか（既定は `false`）。
    /// - Returns: 実数のみで構成された負荷インジケータ。
    static func pollingLoadIndicator(
        from items: [VehiclePIDSelectionItem],
        preferences: [String: OBDPIDRequest] = [:],
        collectsExperimentalPIDs: Bool = false
    ) -> VehiclePIDPollingLoadIndicator {
        let enabled = items.filter {
            $0.isEnabled && (collectsExperimentalPIDs || $0.verificationStatus != .experimental)
        }
        let effective = effectiveEnabledItems(from: enabled, preferences: preferences)
        let highCount = effective.filter { $0.pollingTier == .high }.count
        let experimentalCount = effective.filter { $0.verificationStatus == .experimental }.count
        return VehiclePIDPollingLoadIndicator(
            totalEnabledCount: effective.count,
            highFrequencyEnabledCount: highCount,
            backgroundExperimentalEnabledCount: experimentalCount
        )
    }

    /// 5 系統カテゴリ（エンジン → 熱マネジメント → 駆動 → 走行 → 電装）＋その他・未分類順で表示セクションを構築します。
    ///
    /// 責務: 実験的 PID 表示境界・同一 `canonicalMetricKey` 重複グループ化・状態フィルタ・検索語を一貫適用します。
    /// - Parameters:
    ///   - items: 車両の対応 PID 項目一覧。
    ///   - preferences: 車両に保存された `canonicalMetricKey` ごとの採用元辞書。
    ///   - filter: 収集状態フィルタ。
    ///   - query: ユーザー入力の検索語。
    ///   - showsExperimentalPIDs: `.experimental` 項目を一覧へ表示するかどうか（既定は `false`）。
    ///   - includeEmptyCategories: 該当項目 0 件のカテゴリもセクションに含めるか（既定は `false`）。
    ///   - localizedName: ローカライズキーから表示名を取得するクロージャ。
    /// - Returns: 5 系統＋その他・未分類順のカテゴリセクション一覧。
    static func categorizedSections(
        from items: [VehiclePIDSelectionItem],
        preferences: [String: OBDPIDRequest] = [:],
        filter: FilterOption = .all,
        query: String = "",
        showsExperimentalPIDs: Bool = false,
        includeEmptyCategories: Bool = false,
        localizedName: (String) -> String
    ) -> [VehiclePIDCategorySection] {
        let visibleItems = showsExperimentalPIDs
            ? items
            : items.filter { $0.verificationStatus != .experimental }
        let entries = buildEntries(from: visibleItems, preferences: preferences)
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let filteredEntries = entries.filter {
            matchesEntry($0, filter: filter, query: trimmedQuery, localizedName: localizedName)
        }
        let groupedByCategory = Dictionary(grouping: filteredEntries) { entry in
            entryCategory(entry).map(VehiclePIDSettingsCategory.classified) ?? .other
        }
        return VehiclePIDSettingsCategory.allCases.compactMap { category in
            let categoryEntries = groupedByCategory[category] ?? []
            if categoryEntries.isEmpty && !includeEmptyCategories {
                return nil
            }
            return VehiclePIDCategorySection(id: category, entries: categoryEntries)
        }
    }

    /// 状態フィルタ・実験表示設定・検索文字列に一致する PID 一覧を返します。
    ///
    /// 責務: 表示名解決クロージャを用いて iOS / macOS 同一規則で一覧を絞り込みます。
    /// - Parameters:
    ///   - items: 絞り込み対象の全 PID 項目。
    ///   - filter: 収集状態フィルタ。
    ///   - query: ユーザー入力の検索語。
    ///   - showsExperimentalPIDs: `.experimental` 項目を表示対象に含めるか（既定は `false`）。
    ///   - localizedName: ローカライズキーから表示名を取得するクロージャ。
    /// - Returns: 条件を満たす PID 項目配列。
    static func filteredItems(
        from items: [VehiclePIDSelectionItem],
        filter: FilterOption,
        query: String,
        showsExperimentalPIDs: Bool = false,
        localizedName: (String) -> String
    ) -> [VehiclePIDSelectionItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            guard showsExperimentalPIDs || item.verificationStatus != .experimental else { return false }
            return filter.matches(item) && matchesQuery(item, query: trimmedQuery, localizedName: localizedName)
        }
    }

    /// 1 件の PID 項目が検索文字列に一致するかを判定します。
    ///
    /// 責務: ローカライズ済み名称・`MODE XX · PID YY` 表記・16 進 PID 番号のいずれかで部分一致を判定します。
    /// - Parameters:
    ///   - item: 照合対象の PID 選択項目。
    ///   - query: 前後空白除去済みの検索語。
    ///   - localizedName: ローカライズキーから表示名を取得するクロージャ。
    /// - Returns: 一致する場合は `true`。
    static func matchesQuery(
        _ item: VehiclePIDSelectionItem,
        query: String,
        localizedName: (String) -> String
    ) -> Bool {
        guard !query.isEmpty else { return true }
        let name = item.nameKey.map(localizedName) ?? ""
        let pidHex = (item.id.service == 0x22 || item.id.pid > 0xFF)
            ? String(format: "%04X", item.id.pid)
            : String(format: "%02X", item.id.pid)
        return name.localizedCaseInsensitiveContains(query)
            || servicePIDText(item.id).localizedCaseInsensitiveContains(query)
            || item.id.formattedCode.localizedCaseInsensitiveContains(query)
            || pidHex.localizedCaseInsensitiveContains(query)
    }

    /// Service と PID/DID・任意送信ヘッダーを固定幅 16 進表記へ変換します。
    ///
    /// 責務: 標準 1 バイト PID は `MODE 01 · PID 0C`、拡張 2 バイト DID や送信ヘッダー付き要求は ECU・DID 表記へ整形します。
    /// - Parameter request: 表示対象の Service / PID / ヘッダー要求。
    /// - Returns: 等幅表示・検索向けの識別子ラベル文字列。
    static func servicePIDText(_ request: OBDPIDRequest) -> String {
        let isExtendedPID = request.service == 0x22 || request.pid > 0xFF
        let pidText = isExtendedPID
            ? String(format: "%04X", request.pid)
            : String(format: "%02X", request.pid)
        let kind = request.service == 0x22 ? "DID" : "PID"
        let base = String(format: "MODE %02X · %@ %@", request.service, kind, pidText)
        guard let header = request.header else { return base }
        return String(format: "ECU %03X · %@", header, base)
    }

    /// 可視項目から重複グループと単独エントリを決定的な出現順で組み立てます。
    ///
    /// 責務: 同一 `canonicalMetricKey` に 2 件以上ある候補を重複グループへまとめ、1 件のみまたはキーなしを単独項目にします。
    private static func buildEntries(
        from items: [VehiclePIDSelectionItem],
        preferences: [String: OBDPIDRequest]
    ) -> [VehiclePIDSelectionEntry] {
        let groupedByKey = Dictionary(grouping: items) { normalizedMetricKey($0.canonicalMetricKey) ?? "" }
        var emittedKeys: Set<String> = []
        var entries: [VehiclePIDSelectionEntry] = []
        for item in items {
            guard let key = normalizedMetricKey(item.canonicalMetricKey),
                  let groupItems = groupedByKey[key],
                  groupItems.count >= 2 else {
                entries.append(.single(item))
                continue
            }
            guard emittedKeys.insert(key).inserted else { continue }
            entries.append(.canonicalGroup(makeCanonicalGroup(key: key, items: groupItems, preferences: preferences)))
        }
        return entries
    }

    /// 同一 `canonicalMetricKey` の候補配列から重複グループを生成します。
    ///
    /// 責務: 標準 PID へ推奨フラグを付与し、手動選択または標準優先デフォルトを `selectedRequest` に解決します。
    private static func makeCanonicalGroup(
        key: String,
        items: [VehiclePIDSelectionItem],
        preferences: [String: OBDPIDRequest]
    ) -> VehiclePIDCanonicalMetricGroup {
        let sortedItems = items.sorted(by: isHigherPriority(_:_:))
        let candidates = sortedItems.map { item in
            VehiclePIDCanonicalMetricGroup.Candidate(item: item, isRecommended: !item.isVehicleSpecific)
        }
        let selectedRequest = resolveSelectedRequest(key: key, sortedItems: sortedItems, preferences: preferences)
        let selectedItem = sortedItems.first(where: { $0.id == selectedRequest }) ?? sortedItems[0]
        let category = CanonicalMetricCatalog.descriptor(for: key)?.category ?? selectedItem.category
        let displayNameKey = selectedItem.nameKey
            ?? sortedItems.first(where: { !$0.isVehicleSpecific && $0.nameKey != nil })?.nameKey
            ?? sortedItems.first(where: { $0.nameKey != nil })?.nameKey
        return VehiclePIDCanonicalMetricGroup(
            canonicalMetricKey: key,
            category: category,
            displayNameKey: displayNameKey,
            candidates: candidates,
            selectedRequest: selectedRequest
        )
    }

    /// 有効な PID 一覧に対して同一 `canonicalMetricKey` の重複を 1 件へ解決します。
    ///
    /// 責務: `ReadMajorOBDPIDsUseCase` と同じ重複解決規則で実効ポーリング対象を抽出します。
    private static func effectiveEnabledItems(
        from enabledItems: [VehiclePIDSelectionItem],
        preferences: [String: OBDPIDRequest]
    ) -> [VehiclePIDSelectionItem] {
        let activeItems = enabledItems.filter { !$0.isDeprecated }
        let grouped = Dictionary(grouping: activeItems) { normalizedMetricKey($0.canonicalMetricKey) ?? "" }
        var chosenByKey: [String: OBDPIDRequest] = [:]
        for (key, candidates) in grouped where !key.isEmpty {
            let sorted = candidates.sorted(by: isHigherPriority(_:_:))
            chosenByKey[key] = resolveSelectedRequest(key: key, sortedItems: sorted, preferences: preferences)
        }
        return activeItems.filter { item in
            guard let key = normalizedMetricKey(item.canonicalMetricKey) else { return true }
            return chosenByKey[key] == item.id
        }
    }

    /// 手動採用元選択または標準優先デフォルトで採用する `OBDPIDRequest` を決定します。
    ///
    /// 責務: `preferences[key]` が候補内に存在すれば採用し、未指定時は標準 PID 優先・ソート先頭へフォールバックします。
    private static func resolveSelectedRequest(
        key: String,
        sortedItems: [VehiclePIDSelectionItem],
        preferences: [String: OBDPIDRequest]
    ) -> OBDPIDRequest {
        if let preferred = preferences[key], sortedItems.contains(where: { $0.id == preferred }) {
            return preferred
        }
        if let standard = sortedItems.first(where: { !$0.isVehicleSpecific }) {
            return standard.id
        }
        return sortedItems[0].id
    }

    /// 1 件の表示エントリが収集状態フィルタと検索文字列を満たすかを判定します。
    ///
    /// 責務: 重複グループ時は選択状態によるフィルタ判定と全候補横断の検索語一致を行います。
    private static func matchesEntry(
        _ entry: VehiclePIDSelectionEntry,
        filter: FilterOption,
        query: String,
        localizedName: (String) -> String
    ) -> Bool {
        switch entry {
        case let .single(item):
            return filter.matches(item) && matchesQuery(item, query: query, localizedName: localizedName)
        case let .canonicalGroup(group):
            let matchesFilter: Bool = switch filter {
            case .all: true
            case .enabled: group.isEnabled
            case .disabled: !group.isEnabled
            }
            guard matchesFilter else { return false }
            guard !query.isEmpty else { return true }
            let groupTitleMatch = group.displayNameKey.map(localizedName)?
                .localizedCaseInsensitiveContains(query) ?? false
            return groupTitleMatch || group.candidates.contains {
                matchesQuery($0.item, query: query, localizedName: localizedName)
            }
        }
    }

    /// 表示エントリの所属 5 系統カテゴリを返します（未分類時は `nil`）。
    ///
    /// 責務: 重複グループと単独項目から一様に 5 系統カテゴリ（未分類時は `nil`）を取得します。
    private static func entryCategory(_ entry: VehiclePIDSelectionEntry) -> OBDPIDCategory? {
        switch entry {
        case let .canonicalGroup(group): group.category
        case let .single(item): item.category
        }
    }

    /// 同一 `canonicalMetricKey` 候補間の優先順位を比較します。
    ///
    /// 責務: 標準 PID 優先 → `.verified` 優先 → `priority` 降順 → `revision` 降順 → `request` 昇順で整列します。
    private static func isHigherPriority(_ lhs: VehiclePIDSelectionItem, _ rhs: VehiclePIDSelectionItem) -> Bool {
        if lhs.isVehicleSpecific != rhs.isVehicleSpecific {
            return !lhs.isVehicleSpecific
        }
        if lhs.verificationStatus != rhs.verificationStatus {
            return lhs.verificationStatus == .verified
        }
        if lhs.priority != rhs.priority {
            return lhs.priority > rhs.priority
        }
        if lhs.revision != rhs.revision {
            return lhs.revision > rhs.revision
        }
        return requestTuple(lhs.id) < requestTuple(rhs.id)
    }

    /// 共通指標キーをトリムし、空文字を `nil` に正規化します。
    ///
    /// 責務: 前後空白や空文字によるグループ化漏れを防ぎます。
    private static func normalizedMetricKey(_ rawKey: String?) -> String? {
        guard let trimmed = rawKey?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// 要求識別子を比較可能な昇順タプルへ変換します。
    ///
    /// 責務: `service`, `pid`, `header` による決定的整列キーを提供します。
    private static func requestTuple(_ request: OBDPIDRequest) -> (UInt8, UInt16, Int) {
        (request.service, request.pid, request.header.map(Int.init) ?? -1)
    }
}
