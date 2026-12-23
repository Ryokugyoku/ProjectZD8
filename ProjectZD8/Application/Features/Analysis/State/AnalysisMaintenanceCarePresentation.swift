import Foundation
import ZD8Domain

/// ハブ代表 4 整備ケア目安と部位別 4 ドメイン整備分離リストを構築する純粋プレゼンテーションモデルです。
nonisolated enum AnalysisMaintenanceCarePresentation {
    /// 次回設定目安の 1 部品分の表示行モデルです。
    nonisolated struct CareItem: Equatable, Identifiable, Sendable {
        /// `Identifiable` 用部品 ID 文字列です。
        let id: String
        /// 標準カタログの部品 ID です。
        let partID: MaintenanceCatalogPartID
        /// 部品名称のローカライズキーです。
        let partNameKey: String
        /// 所属する解析 4 ドメイン集合です。
        let domains: Set<AnalysisMaintenanceDomain>
        /// 設定目安に対する余裕段階です。
        let level: AnalysisMaintenanceDueLevel
        /// 余裕段階のローカライズキーです。
        let levelKey: String
        /// 前回実施日時です。
        let lastPerformedAt: Date
        /// 設定目安までの残り走行距離（km、負値は超過）です。
        let remainingKilometers: Double?
        /// 設定目安までの残り日数（負値は超過）です。
        let remainingDays: Int?
        /// 設定目安までの単純差を表すローカライズキーです。
        let differenceSummaryKey: String
        /// 日本語表示用の単純差テキストです（診断・寿命予測表現を除外）。
        let differenceTextJA: String
        /// 英語表示用の単純差テキストです（診断・寿命予測表現を除外）。
        let differenceTextEN: String

        /// 指定したロケールとバンドルを用いて設定目安との単純差文字列を解決します。
        ///
        /// 責務: `differenceSummaryKey` と距離・日数の絶対値から全対応言語の客観差表現を生成します。
        /// - Parameters:
        ///   - locale: 解決対象のロケール。
        ///   - bundle: ローカライズ文字列を取得する基準バンドル。
        /// - Returns: 解決済みの単純差文字列。
        func localizedDifferenceText(
            locale: Locale = .autoupdatingCurrent,
            bundle: Bundle = .main
        ) -> String {
            let targetBundle = SessionLogAnalysisTextFormatter.resolvedBundle(for: locale, baseBundle: bundle)
            let format = targetBundle.localizedString(forKey: differenceSummaryKey, value: nil, table: nil)
            if let km = remainingKilometers, km.isFinite {
                return String(format: format, locale: locale, Int64(abs(km).rounded()))
            }
            if let days = remainingDays {
                return String(format: format, locale: locale, Int64(abs(days)))
            }
            return format
        }
    }

    /// 完了済み整備作業明細 1 件の表示行モデルです。
    nonisolated struct RecordItem: Equatable, Identifiable, Sendable {
        /// 明細行の一意識別子です。
        let id: UUID
        /// 実施日時です。
        let performedAt: Date
        /// 実施時走行距離の整形文字列です。
        let odometerText: String?
        /// カタログ部品のローカライズキーです（自由入力時は `nil`）。
        let partNameKey: String?
        /// 自由入力部品名です。
        let customPartName: String
        /// 作業種別です。
        let workType: MaintenanceWorkType
        /// 作業種別のローカライズキーです。
        let workTypeKey: String
        /// 粘度・規格などの仕様サマリーです。
        let specificationSummary: String?
        /// 記録メモです。
        let notes: String
    }

    /// 部位別詳細画面向けの単一ドメイン分離済み整備セクションです。
    nonisolated struct DomainSection: Equatable, Sendable {
        /// 対象の解析整備ドメインです。
        let domain: AnalysisMaintenanceDomain
        /// ドメイン見出しのローカライズキーです。
        let titleKey: String
        /// 当該ドメインに属する次回設定目安一覧です。
        let dueItems: [CareItem]
        /// 当該ドメインに属する完了済み整備履歴一覧です。
        let recordItems: [RecordItem]
        /// 目安・履歴の双方とも 0 件かを示します。
        var isEmpty: Bool { dueItems.isEmpty && recordItems.isEmpty }
        /// 空状態時の案内ローカライズキーです。
        let emptyMessageKey: String
    }

    /// 全体解析ハブ用の代表ケア目安（最大 4 件）を構築します。
    ///
    /// 責務: 優先順（超過→接近→余裕）の上位項目を抽出し、設定目安までの単純差表示へ変換します。
    /// - Parameters:
    ///   - summary: 車両の整備統合サマリー。
    ///   - limit: 表示上限件数（既定 4）。
    /// - Returns: 代表ケア目安配列。
    static func representativeCareItems(
        from summary: AnalysisMaintenanceSummary,
        limit: Int = 4
    ) -> [CareItem] {
        let count = max(0, limit)
        return summary.dueItems
            .prefix(count)
            .map(makeCareItem(from:))
    }

    /// 指定解析ドメインに厳密分離された次回目安・完了履歴セクションを構築します。
    ///
    /// 責務: 他領域（足回り・ブレーキ・エアコン・車体・`other` 等）を混在させず対象ドメイン項目だけを整形します。
    /// - Parameters:
    ///   - domain: 対象の解析ドメイン。
    ///   - summary: 車両の整備統合サマリー。
    /// - Returns: ドメイン分離済み整備セクション。
    static func domainSection(
        for domain: AnalysisMaintenanceDomain,
        from summary: AnalysisMaintenanceSummary
    ) -> DomainSection {
        let due = summary.dueItems(in: domain).map(makeCareItem(from:))
        let records = summary.recordItems(in: domain).map(makeRecordItem(from:))
        return DomainSection(
            domain: domain,
            titleKey: domain.localizationKey,
            dueItems: due,
            recordItems: records,
            emptyMessageKey: "analysis.maintenance.domain_empty"
        )
    }

    /// 次回目安 DTO を安全表現の `CareItem` へ変換します。
    ///
    /// 責務: 距離・日数の単純差から「設定目安まで 約 X km」形式の客観表現を組み立てます。
    private static func makeCareItem(from item: AnalysisMaintenanceDueItem) -> CareItem {
        let diff = formatDifference(
            remainingKilometers: item.remainingKilometers,
            remainingDays: item.remainingDays
        )
        return CareItem(
            id: item.partID.rawValue,
            partID: item.partID,
            partNameKey: "maintenance.catalog.part.\(item.partID.rawValue)",
            domains: item.domains,
            level: item.level,
            levelKey: item.level.localizationKey,
            lastPerformedAt: item.lastPerformedAt,
            remainingKilometers: item.remainingKilometers,
            remainingDays: item.remainingDays,
            differenceSummaryKey: diff.key,
            differenceTextJA: diff.ja,
            differenceTextEN: diff.en
        )
    }

    /// 完了済み整備明細 DTO を表示用 `RecordItem` へ変換します。
    ///
    /// 責務: 部品名キー・作業種別キー・オドメーター表記を純粋値へ整形します。
    private static func makeRecordItem(from item: AnalysisMaintenanceRecordItem) -> RecordItem {
        let odoText = AnalysisMetricFormatter.optionalUnitText(
            item.odometerKilometers,
            unit: "km",
            fractionDigits: 0
        )
        return RecordItem(
            id: item.workItemID,
            performedAt: item.performedAt,
            odometerText: odoText,
            partNameKey: item.partID.map { "maintenance.catalog.part.\($0.rawValue)" },
            customPartName: item.customPartName,
            workType: item.workType,
            workTypeKey: workTypeLocalizationKey(item.workType),
            specificationSummary: item.specificationSummary,
            notes: item.notes
        )
    }

    /// 距離または日数の残り目安から客観的な単純差文言を生成します。
    ///
    /// 責務: 「残」「寿命」「予測」「交換推奨」などの禁止表現を一切含まない比較差表現を返します。
    private static func formatDifference(
        remainingKilometers: Double?,
        remainingDays: Int?
    ) -> (key: String, ja: String, en: String) {
        if let km = remainingKilometers, km.isFinite {
            let rounded = Int(abs(km).rounded())
            if km >= 0 {
                return (
                    "analysis.maintenance.target_remaining_km",
                    "設定目安まで 約 \(rounded) km",
                    "Approx. \(rounded) km to target"
                )
            }
            return (
                "analysis.maintenance.target_exceeded_km",
                "設定目安から 約 \(rounded) km 超過",
                "Approx. \(rounded) km past target"
            )
        }
        if let days = remainingDays {
            let absDays = abs(days)
            if days >= 0 {
                return (
                    "analysis.maintenance.target_remaining_days",
                    "設定目安まで 約 \(absDays) 日",
                    "Approx. \(absDays) days to target"
                )
            }
            return (
                "analysis.maintenance.target_exceeded_days",
                "設定目安から 約 \(absDays) 日超過",
                "Approx. \(absDays) days past target"
            )
        }
        return (
            "analysis.maintenance.target_configured",
            "設定目安あり",
            "Target configured"
        )
    }

    /// `MaintenanceWorkType` に対応する固定ローカライズキーを返します。
    ///
    /// 責務: `Maintenance` Feature の具象型を参照せず作業種別キーを解決します。
    private static func workTypeLocalizationKey(_ workType: MaintenanceWorkType) -> String {
        switch workType {
        case .periodicReplacement: "maintenance.work_type.periodic_replacement"
        case .inspection: "maintenance.work_type.inspection"
        case .partReplacement: "maintenance.work_type.part_replacement"
        case .unitSwap: "maintenance.work_type.unit_swap"
        case .overhaul: "maintenance.work_type.overhaul"
        case .installation: "maintenance.work_type.installation"
        case .troubleshooting: "maintenance.work_type.troubleshooting"
        }
    }
}
