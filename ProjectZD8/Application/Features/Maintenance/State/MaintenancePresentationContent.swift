import Foundation
import ZD8Domain

/// iOS / macOS 共通で Maintenance 画面の表示判定・集計・検索を担う SwiftUI 非依存の純粋ロジックです。
enum MaintenancePresentationContent {
    /// 整備一覧上部のサマリー数値です。
    struct SummaryMetrics: Equatable, Sendable {
        /// 対象車両の整備記録総件数です。
        let recordCount: Int
        /// 未修理の傷件数です。
        let unrepairedDamageCount: Int
        /// 交換期限を超過している部品数です。
        let overdueCount: Int
        /// 交換期限が近い部品数です。
        let soonCount: Int

        /// 要注意の交換期限（超過＋間近）件数です。
        var attentionDueCount: Int {
            overdueCount + soonCount
        }
    }

    /// 整備一覧上部に表示するステータスバナー種別です。
    enum StatusBanner: Equatable, Sendable {
        /// 同期・削除などの失敗バナーです。
        case error(key: String)
        /// CloudKit 同期中バナーです。
        case syncing
        /// 同期完了日時バナーです。
        case synced(Date)
    }

    /// 締結トルク・チェックリストの完了集計です。
    struct TorqueSummary: Equatable, Sendable {
        /// 締結完了済みの本数です。
        let checkedCount: Int
        /// 全締結本数です。
        let totalCount: Int

        /// すべての締結が完了しているかどうかを返します。
        var isAllChecked: Bool {
            totalCount > 0 && checkedCount == totalCount
        }
    }

    /// 選択車両における整備記録件数・未修理傷数・交換期限アラート数を集計します。
    ///
    /// 責務: 車両切替・記録更新に追従する純粋な集計サマリーを生成します。
    /// - Parameters:
    ///   - records: 削除済み墓石を除く整備記録一覧。
    ///   - selectedVehicleID: 現在選択中の車両 ID。
    ///   - dueStatuses: 対象車両の交換期限判定一覧。
    /// - Returns: 算出済みのサマリー指標。
    static func summaryMetrics(
        records: [MaintenanceRecord],
        selectedVehicleID: VehicleID?,
        dueStatuses: [MaintenanceDueStatus]
    ) -> SummaryMetrics {
        let vehicleRecords = records.filter { selectedVehicleID == nil || $0.vehicleID == selectedVehicleID }
        let unrepairedCount = selectedVehicleID.map {
            MaintenanceDamageOverview.unrepaired(records: records, vehicleID: $0).count
        } ?? 0
        let overdueCount = dueStatuses.filter { $0.level == .overdue }.count
        let soonCount = dueStatuses.filter { $0.level == .soon }.count
        return SummaryMetrics(
            recordCount: vehicleRecords.count,
            unrepairedDamageCount: unrepairedCount,
            overdueCount: overdueCount,
            soonCount: soonCount
        )
    }

    /// 一覧上部に表示すべきステータスバナー種別を解決します。
    ///
    /// 責務: エラー・同期中・最終同期日時の優先順位を一元判定します。
    /// - Parameter state: 現在の整備状態。
    /// - Returns: 表示すべきバナー種別。表示不要時は `nil`。
    static func statusBanner(for state: MaintenanceState) -> StatusBanner? {
        if let failureKey = state.failureKey {
            return .error(key: failureKey)
        }
        if isSyncing(state) {
            return .syncing
        }
        if let lastSynchronizedAt = state.lastSynchronizedAt {
            return .synced(lastSynchronizedAt)
        }
        return nil
    }

    /// 同期処理が進行中かどうかを返します。
    ///
    /// 責務: `isSyncing` フラグと `phase == .syncing` の双方を統一判定します。
    /// - Parameter state: 現在の整備状態。
    /// - Returns: 同期中の場合は `true`。
    static func isSyncing(_ state: MaintenanceState) -> Bool {
        state.isSyncing || state.phase == .syncing
    }

    /// 現在の編集入力を保存できるかを返します。
    ///
    /// 責務: 入力検証と保存中二重送信防止を組み合わせて保存可否を判定します。
    /// - Parameters:
    ///   - draft: 編集中のドラフト。
    ///   - phase: 現在の整備フェーズ。
    /// - Returns: 保存実行可能な場合は `true`。
    static func canSave(draft: MaintenanceEditorDraft, phase: MaintenanceState.Phase) -> Bool {
        MaintenanceDraftValidator.issues(for: draft).isEmpty && phase != .saving
    }

    /// エディタ見出し用のローカライズキーを返します。
    ///
    /// 責務: 新規作成か既存記録編集かに応じたタイトルキーを切り替えます。
    /// - Parameter draft: 編集中のドラフト。
    /// - Returns: 見出しのローカライズキー。
    static func editorTitleKey(for draft: MaintenanceEditorDraft) -> String {
        draft.recordID == nil ? "maintenance.editor.title.new" : "maintenance.editor.title.edit"
    }

    /// 交換期限一覧から最優先で強調表示すべき 1 件を選びます。
    ///
    /// 責務: 超過または間近の項目を優先し、なければ先頭項目を返します。
    /// - Parameter statuses: 急ぐ順に並んだ交換期限一覧。
    /// - Returns: 最優先項目。空なら `nil`。
    static func urgentDueStatus(in statuses: [MaintenanceDueStatus]) -> MaintenanceDueStatus? {
        statuses.first { $0.level == .overdue || $0.level == .soon } ?? statuses.first
    }

    /// 交換期限に対する消費進捗率（0.05〜1.0）を算出します。
    ///
    /// 責務: 残り距離または残り日数とカタログ規定間隔からプログレスバー用の割合を返します。
    /// - Parameters:
    ///   - status: 対象の交換期限状態。
    ///   - catalog: 規定間隔を引く部品カタログ。
    /// - Returns: 消費割合（0.05〜1.0）。算出不能時は `nil`。
    static func dueProgressFraction(
        for status: MaintenanceDueStatus,
        catalog: MaintenanceCatalog
    ) -> Double? {
        guard let interval = catalog.part(for: status.partID)?.defaultInterval else { return nil }
        if let totalKm = interval.kilometers, totalKm > 0,
           let remainingKm = status.remainingKilometers {
            let ratio = 1.0 - (remainingKm / totalKm)
            return min(max(ratio, 0.05), 1.0)
        }
        if let totalMonths = interval.months, totalMonths > 0,
           let remainingDays = status.remainingDays {
            let totalDays = Double(totalMonths) * 30.0
            let ratio = 1.0 - (Double(remainingDays) / totalDays)
            return min(max(ratio, 0.05), 1.0)
        }
        return nil
    }

    /// 整備記録の代表的な領域ローカライズキーを返します。
    ///
    /// 責務: 損傷記録は外装領域、整備記録は先頭明細の領域キーを解決します。
    /// - Parameters:
    ///   - record: 対象の整備記録。
    ///   - catalog: 領域定義を引くカタログ。
    /// - Returns: 領域のローカライズキー。特定できない場合は `nil`。
    static func primaryAreaLocalizationKey(
        for record: MaintenanceRecord,
        catalog: MaintenanceCatalog
    ) -> String? {
        if record.isDamageReport {
            return catalog.areas.first(where: { $0.id == "body" })?.localizationKey
                ?? "maintenance.catalog.area.body"
        }
        guard let firstPartID = record.workItems.first?.partID,
              let areaID = firstPartID.rawValue.split(separator: ".").first.map(String.init) else {
            return nil
        }
        return catalog.areas.first(where: { $0.id == areaID })?.localizationKey
    }

    /// 整備記録に含まれる締結トルク本数と確認済み本数を集計します。
    ///
    /// 責務: 分解・締結グループ内の全チェックリストを合算して要約します。
    /// - Parameter record: 対象の整備記録。
    /// - Returns: 締結完了本数と総本数の要約。
    static func torqueSummary(for record: MaintenanceRecord) -> TorqueSummary {
        var total = 0
        var checked = 0
        for group in record.fastenerGroups {
            total += group.installations.count
            checked += group.installations.filter { $0.tightenedAt != nil }.count
        }
        return TorqueSummary(checkedCount: checked, totalCount: total)
    }

    /// 車両一覧およびヘッダー表示向けの車両名称を返します。
    ///
    /// 責務: 車両名が空の場合は識別子にフォールバックし、両方空の場合は `nil` を返します。
    /// - Parameter vehicle: 対象の車両プロフィール。
    /// - Returns: 表示文字列。未設定時は `nil`。
    static func displayVehicleName(for vehicle: VehicleProfile) -> String? {
        let trimmedName = vehicle.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            return trimmedName
        }
        let trimmedIdentifier = vehicle.displayIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedIdentifier.isEmpty ? nil : trimmedIdentifier
    }

    /// 検索クエリに一致する整備記録だけを抽出します。
    ///
    /// 責務: 表題・メモ・作業項目名・入力フィールド・締結部位名・店名を対象に大文字小文字を区別せず検索します。
    /// - Parameters:
    ///   - records: 検索元の記録配列。
    ///   - query: 検索クエリ文字列。
    /// - Returns: 一致した記録配列。検索語が空なら元の配列を返します。
    static func filteredRecords(_ records: [MaintenanceRecord], query: String) -> [MaintenanceRecord] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return records }
        return records.filter { matchesQuery($0, trimmedQuery: trimmed) }
    }

    /// 1 件の記録が検索語に一致するかを判定します。
    ///
    /// 責務: 記録のテキスト属性・明細・締結情報に検索語が含まれるかを調べます。
    private static func matchesQuery(_ record: MaintenanceRecord, trimmedQuery: String) -> Bool {
        let shopName = MaintenanceRecordEditing.shopName(record.performer)
        let baseTexts = [record.title, record.notes, shopName, record.damage?.discoveredPlace ?? ""]
        if baseTexts.contains(where: { $0.localizedCaseInsensitiveContains(trimmedQuery) }) {
            return true
        }
        if record.workItems.contains(where: { matchesWorkItem($0, trimmedQuery: trimmedQuery) }) {
            return true
        }
        return record.fastenerGroups.contains {
            $0.name.localizedCaseInsensitiveContains(trimmedQuery)
                || $0.removalNotes.localizedCaseInsensitiveContains(trimmedQuery)
        }
    }

    /// 1 件の作業明細が検索語に一致するかを判定します。
    ///
    /// 責務: カスタム部品名・部品 ID・作業入力テキストのいずれかに一致するかを確認します。
    private static func matchesWorkItem(_ item: MaintenanceWorkItem, trimmedQuery: String) -> Bool {
        if item.customPartName.localizedCaseInsensitiveContains(trimmedQuery) {
            return true
        }
        if let partID = item.partID, partID.rawValue.localizedCaseInsensitiveContains(trimmedQuery) {
            return true
        }
        return item.fieldValues.values.contains { value in
            switch value {
            case let .text(text): text.localizedCaseInsensitiveContains(trimmedQuery)
            case let .choice(choice): choice.localizedCaseInsensitiveContains(trimmedQuery)
            case let .choices(choices): choices.contains { $0.localizedCaseInsensitiveContains(trimmedQuery) }
            case .number, .flag: false
            }
        }
    }
}
