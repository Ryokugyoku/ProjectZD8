import Foundation
import ZD8Domain

/// `Analysis` 層が受け取る車両別の整備統合サマリー DTO です。
nonisolated struct AnalysisMaintenanceSummary: Equatable, Sendable {
    /// 整備記録が存在しない状態の空サマリーです。
    static let empty = AnalysisMaintenanceSummary(
        dueItems: [],
        recordItems: [],
        latestEngineOilMetadata: nil
    )

    /// 優先順（超過→接近→余裕）に並んだ次回目安一覧です。
    let dueItems: [AnalysisMaintenanceDueItem]
    /// 実施日時降順の完了済み整備明細一覧です。
    let recordItems: [AnalysisMaintenanceRecordItem]
    /// 最新のエンジンオイル整備メタデータです。未記録時は `nil`。
    let latestEngineOilMetadata: AnalysisOilMaintenanceMetadata?

    /// 次回目安が設定されているケア項目総数です。
    var careItemCount: Int { dueItems.count }

    /// 目安超過または接近に該当する確認目安項目数です。
    var attentionCount: Int {
        dueItems.filter { $0.level == .overdue || $0.level == .soon }.count
    }

    /// 指定解析ドメインに属する次回目安項目を優先順で返します。
    ///
    /// 責務: `MaintenancePartAnalysisDomainMapper` で分類された 4 ドメインへ該当部品の交換目安を絞り込みます。
    /// - Parameter domain: 絞り込む解析ドメイン。
    /// - Returns: 対象ドメインに属する交換目安項目配列。
    func dueItems(in domain: AnalysisMaintenanceDomain) -> [AnalysisMaintenanceDueItem] {
        dueItems.filter { $0.domains.contains(domain) }
    }

    /// 指定解析ドメインに属する完了済み整備履歴を返します。
    ///
    /// 責務: 部位別詳細画面へ混在なく該当ドメインの整備記録だけを提供します。
    /// - Parameter domain: 絞り込む解析ドメイン。
    /// - Returns: 対象ドメインに属する整備明細配列。
    func recordItems(in domain: AnalysisMaintenanceDomain) -> [AnalysisMaintenanceRecordItem] {
        recordItems.filter { $0.domains.contains(domain) }
    }
}
