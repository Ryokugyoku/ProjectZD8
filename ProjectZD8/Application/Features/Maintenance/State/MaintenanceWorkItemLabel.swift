import Foundation
import ZD8Domain

/// 明細の見出しと選べる作業の型です。
nonisolated struct MaintenanceWorkItemLabel: Equatable, Sendable {
    /// 部品のローカライズキーです。部品なしやカタログにない部品は nil。
    let partLocalizationKey: String?
    /// 自由記録の部品名です。
    let customPartName: String
    /// 作業の型のローカライズキーです。
    let workTypeLocalizationKey: String
    /// この明細で選べる作業の型です。
    let availableWorkTypes: [MaintenanceWorkType]

    /// 明細から見出しの要素を作ります。
    ///
    /// 責務: 部品の作業の型を選択肢にし、部品がなければ全種類を選択肢にします。
    /// - Parameters:
    ///   - item: 対象の明細。
    ///   - catalog: 部品を引くカタログ。
    /// - Returns: 見出しの要素。
    static func make(item: MaintenanceWorkItem, catalog: MaintenanceCatalog) -> MaintenanceWorkItemLabel {
        let part = item.partID.flatMap { catalog.part(for: $0) }
        return MaintenanceWorkItemLabel(
            partLocalizationKey: part?.localizationKey,
            customPartName: item.customPartName,
            workTypeLocalizationKey: item.workType.localizationKey,
            availableWorkTypes: part?.workTypes ?? MaintenanceWorkType.allCases
        )
    }
}
