import Foundation
import ZD8Domain

/// iOS / macOS 共通で PID 設定画面の絞り込み・検索・表記整形を担う SwiftUI 非依存の純粋ロジックです。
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

    /// 状態フィルタと検索文字列の両方に一致する PID 一覧を返します。
    ///
    /// 責務: 表示名解決クロージャを用いて iOS / macOS 同一規則で一覧を絞り込みます。
    /// - Parameters:
    ///   - items: 絞り込み対象の全 PID 項目。
    ///   - filter: 収集状態フィルタ。
    ///   - query: ユーザー入力の検索語。
    ///   - localizedName: ローカライズキーから表示名を取得するクロージャ。
    /// - Returns: 条件を満たす PID 項目配列。
    static func filteredItems(
        from items: [VehiclePIDSelectionItem],
        filter: FilterOption,
        query: String,
        localizedName: (String) -> String
    ) -> [VehiclePIDSelectionItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter { item in
            filter.matches(item) && matchesQuery(item, query: trimmedQuery, localizedName: localizedName)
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
}
