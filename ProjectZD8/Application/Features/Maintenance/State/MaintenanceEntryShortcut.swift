import Foundation
import ZD8Domain

/// 「記録する」シートに並べる、複数の明細をまとめて作る入口です。
nonisolated struct MaintenanceEntryShortcut: Equatable, Sendable {
    /// 入口の1明細に相当する部品と作業の型です。
    nonisolated struct Item: Equatable, Sendable {
        /// 作成する明細の部品IDです。
        let partID: MaintenanceCatalogPartID
        /// 作成する明細の作業の型です。
        let workType: MaintenanceWorkType
    }

    /// 入口を識別する文字列です。
    let id: String
    /// 表示名のローカライズキーです。
    let localizationKey: String
    /// 作成する明細です。
    let items: [Item]
}
