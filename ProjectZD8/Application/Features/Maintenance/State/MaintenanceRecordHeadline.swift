import Foundation
import ZD8Domain

/// 一覧の見出しに使う要素です。View が文言を組み立てます。
nonisolated struct MaintenanceRecordHeadline: Equatable, Sendable {
    /// 手入力された表題です。あるときは他の要素を使いません。
    let customTitle: String?
    /// 最初の明細の部品のローカライズキーです。
    let partLocalizationKey: String?
    /// 部品なしの明細の部品名です。
    let customPartName: String?
    /// 最初の明細の作業の型のローカライズキーです。
    let workTypeLocalizationKey: String?
    /// 最初の明細以外の明細数です。
    let additionalItemCount: Int
    /// 損傷の記録の種類のローカライズキーです。種類が未選択なら nil です。
    let damageKindLocalizationKey: String?
    /// 損傷の記録の場所のローカライズキーです。場所の順に並びます。
    let damageLocationLocalizationKeys: [String]

    /// 損傷の要素を持たない見出しを作ります。
    init(
        customTitle: String?,
        partLocalizationKey: String?,
        customPartName: String?,
        workTypeLocalizationKey: String?,
        additionalItemCount: Int,
        damageKindLocalizationKey: String? = nil,
        damageLocationLocalizationKeys: [String] = []
    ) {
        self.customTitle = customTitle
        self.partLocalizationKey = partLocalizationKey
        self.customPartName = customPartName
        self.workTypeLocalizationKey = workTypeLocalizationKey
        self.additionalItemCount = additionalItemCount
        self.damageKindLocalizationKey = damageKindLocalizationKey
        self.damageLocationLocalizationKeys = damageLocationLocalizationKeys
    }

    /// 記録から見出しの要素を作ります。
    ///
    /// 責務: 手入力の表題を優先し、なければ最初の明細と残りの件数から作ります。
    /// - Parameters:
    ///   - record: 見出しを作る記録。
    ///   - catalog: 部品の表示名キーを引くカタログ。
    /// - Returns: 見出しの要素。
    static func make(record: MaintenanceRecord, catalog: MaintenanceCatalog) -> MaintenanceRecordHeadline {
        let title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if record.isTitleCustomized, !title.isEmpty {
            return MaintenanceRecordHeadline(
                customTitle: record.title,
                partLocalizationKey: nil,
                customPartName: nil,
                workTypeLocalizationKey: nil,
                additionalItemCount: 0
            )
        }
        if let damage = record.damage {
            return MaintenanceRecordHeadline(
                customTitle: nil,
                partLocalizationKey: nil,
                customPartName: nil,
                workTypeLocalizationKey: nil,
                additionalItemCount: 0,
                damageKindLocalizationKey: damage.kind?.localizationKey,
                damageLocationLocalizationKeys: damage.locations.map(\.localizationKey)
            )
        }
        guard let first = record.workItems.first else {
            return MaintenanceRecordHeadline(
                customTitle: nil,
                partLocalizationKey: nil,
                customPartName: nil,
                workTypeLocalizationKey: nil,
                additionalItemCount: 0
            )
        }
        let name = first.customPartName.trimmingCharacters(in: .whitespacesAndNewlines)
        return MaintenanceRecordHeadline(
            customTitle: nil,
            partLocalizationKey: first.partID.flatMap { catalog.part(for: $0)?.localizationKey },
            customPartName: first.partID == nil && !name.isEmpty ? first.customPartName : nil,
            workTypeLocalizationKey: first.workType.localizationKey,
            additionalItemCount: record.workItems.count - 1
        )
    }
}
