import Foundation
import ZD8Domain

/// `MaintenanceRecordRepository` と `MaintenanceDueStatusCalculator` を用いて
/// `AnalysisMaintenanceReadPort` を実装するアダプターです（C2: `Analysis` 層の `Maintenance` 具象型非依存を保証）。
nonisolated struct AnalysisMaintenanceReadAdapter: AnalysisMaintenanceReadPort {
    /// エンジンオイルを識別する標準部品 ID 文字列です。
    private static let engineOilPartID = "engine.lubrication.engine_oil"
    /// オイル粘度項目のフィールド ID です。
    private static let viscosityFieldID = MaintenanceFieldID(rawValue: "viscosity")
    /// オイル規格項目のフィールド ID です。
    private static let oilStandardFieldID = MaintenanceFieldID(rawValue: "oil_standard")

    /// 整備記録の永続化境界です。
    private let repository: any MaintenanceRecordRepository
    /// 既定交換目安を引く整備標準カタログです。
    private let catalog: MaintenanceCatalog
    /// 日数計算に使用するカレンダーです。
    private let calendar: Calendar

    /// 依存保存先とカタログを注入して生成します。
    ///
    /// 責務: `Analysis` 層と `Maintenance` 層の境界アダプターを構成します。
    init(
        repository: any MaintenanceRecordRepository,
        catalog: MaintenanceCatalog = MaintenanceStandardCatalog.catalog,
        calendar: Calendar = .current
    ) {
        self.repository = repository
        self.catalog = catalog
        self.calendar = calendar
    }

    /// 指定車両・アカウントの整備次回目安・4ドメイン別記録・最新オイルメタデータを読み込みます。
    ///
    /// 責務: 削除墓石を除外し、`MaintenanceDueStatusCalculator` による交換目安算出とオイル仕様抽出を DTO へ変換します。
    func loadSummary(
        vehicleID: VehicleID,
        accountIdentifier: String,
        currentOdometerKilometers: Double?,
        referenceDate: Date
    ) async throws -> AnalysisMaintenanceSummary {
        try Task.checkCancellation()
        let allRecords = try await repository.records(for: accountIdentifier)
        try Task.checkCancellation()

        let activeRecords = allRecords.filter { $0.vehicleID == vehicleID && $0.deletedAt == nil }
        let statuses = MaintenanceDueStatusCalculator.statuses(
            records: activeRecords,
            vehicleID: vehicleID,
            catalog: catalog,
            currentOdometer: currentOdometerKilometers,
            now: referenceDate,
            calendar: calendar
        )
        let dueItems = statuses.map(Self.mapDueStatus)
        let completedRecords = activeRecords
            .filter { $0.status == .completed && !$0.isDamageReport }
            .sorted { lhs, rhs in
                if lhs.performedAt != rhs.performedAt {
                    return lhs.performedAt > rhs.performedAt
                }
                return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
            }
        let recordItems = Self.mapRecordItems(from: completedRecords)
        let oilMetadata = Self.extractLatestEngineOilMetadata(from: completedRecords)
        return AnalysisMaintenanceSummary(
            dueItems: dueItems,
            recordItems: recordItems,
            latestEngineOilMetadata: oilMetadata
        )
    }

    /// `MaintenanceDueStatus` を `Analysis` 用 DTO へ変換します。
    ///
    /// 責務: `MaintenancePartAnalysisDomainMapper` で所属 4 ドメインを付与して返します。
    private static func mapDueStatus(_ status: MaintenanceDueStatus) -> AnalysisMaintenanceDueItem {
        let level: AnalysisMaintenanceDueLevel = switch status.level {
        case .overdue: .overdue
        case .soon: .soon
        case .ok: .ok
        }
        return AnalysisMaintenanceDueItem(
            partID: status.partID,
            domains: MaintenancePartAnalysisDomainMapper.domains(for: status.partID),
            lastPerformedAt: status.lastPerformedAt,
            lastOdometerKilometers: status.lastOdometerKilometers,
            dueDate: status.dueDate,
            dueOdometerKilometers: status.dueOdometerKilometers,
            remainingKilometers: status.remainingKilometers,
            remainingDays: status.remainingDays,
            level: level
        )
    }

    /// 完了済み整備記録群から 4 ドメイン分類済みの明細一覧を構築します。
    ///
    /// 責務: 部位別画面表示用の軽量明細 DTO を実施日時降順で生成します。
    private static func mapRecordItems(from records: [MaintenanceRecord]) -> [AnalysisMaintenanceRecordItem] {
        records.flatMap { record in
            record.workItems.map { item in
                let domains = item.partID.map { MaintenancePartAnalysisDomainMapper.domains(for: $0) } ?? []
                return AnalysisMaintenanceRecordItem(
                    recordID: record.id,
                    workItemID: item.id,
                    performedAt: record.performedAt,
                    odometerKilometers: record.odometerKilometers,
                    partID: item.partID,
                    customPartName: item.customPartName,
                    domains: domains,
                    workType: item.workType,
                    specificationSummary: makeSpecificationSummary(for: item),
                    notes: item.notes.isEmpty ? record.notes : item.notes
                )
            }
        }
    }

    /// 最新の `engine.lubrication.engine_oil` 明細から粘度・規格メタデータを抽出します。
    ///
    /// 責務: 実施日時降順の先頭に一致するエンジンオイル記録の粘度・規格・製品名を取り出します。
    private static func extractLatestEngineOilMetadata(
        from completedRecords: [MaintenanceRecord]
    ) -> AnalysisOilMaintenanceMetadata? {
        for record in completedRecords {
            for item in record.workItems where item.partID?.rawValue == engineOilPartID {
                let viscosity = stringFieldValue(item.fieldValues[viscosityFieldID])
                let standard = stringFieldValue(item.fieldValues[oilStandardFieldID])
                let product = nonEmpty(item[text: .productName])
                let spec = nonEmpty(item[text: .specification])
                return AnalysisOilMaintenanceMetadata(
                    performedAt: record.performedAt,
                    viscosityCode: viscosity,
                    oilStandard: standard,
                    productName: product,
                    specification: spec
                )
            }
        }
        return nil
    }

    /// 明細行の仕様・粘度・製品名から簡潔な表示用テキストを組み立てます。
    ///
    /// 責務: 入力済み仕様項目を中点区切りで結合し、すべて空なら `nil` を返します。
    private static func makeSpecificationSummary(for item: MaintenanceWorkItem) -> String? {
        let parts = [
            stringFieldValue(item.fieldValues[viscosityFieldID]),
            stringFieldValue(item.fieldValues[oilStandardFieldID]),
            nonEmpty(item[text: .productName]),
            nonEmpty(item[text: .specification])
        ].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " / ")
    }

    /// `MaintenanceFieldValue` から文字列値を安全に取り出します。
    ///
    /// 責務: `.choice` と `.text` の双方を統一して非空文字列へ変換します。
    private static func stringFieldValue(_ value: MaintenanceFieldValue?) -> String? {
        switch value {
        case let .choice(raw), let .text(raw):
            return nonEmpty(raw)
        default:
            return nil
        }
    }

    /// 前後空白を除去して空文字列を `nil` に正規化します。
    ///
    /// 責務: 空白のみ入力を未設定として扱います。
    private static func nonEmpty(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
