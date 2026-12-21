import Foundation
import ZD8Domain

/// 締結グループのチェックリスト(本数・✓・写真)の純粋な更新規則です。
nonisolated enum MaintenanceFastenerChecklist {
    /// 画面のステッパーで選べる本数の上限です。`resized` 自体は上限を持ちません。
    static let maximumBoltCount = 200

    /// グループの本数として表示する値です。
    ///
    /// 責務: 本数の指定があればそれを、なければチェックリストの本数を返します。
    /// - Parameter group: 対象のグループ。
    /// - Returns: 本数。
    static func boltCount(of group: MaintenanceFastenerGroup) -> Int {
        group.expectedCount ?? group.installations.count
    }

    /// 本数を変えたグループを返します。
    ///
    /// 責務: 既存の1本ごとの記録を先頭から保ち、足りなければ番号つきの位置で末尾に足し、多ければ末尾から捨てます。
    /// - Parameters:
    ///   - group: 対象のグループ。
    ///   - boltCount: 新しい本数。0未満は0として扱います。
    /// - Returns: 本数を反映したグループ。
    static func resized(_ group: MaintenanceFastenerGroup, boltCount: Int) -> MaintenanceFastenerGroup {
        let count = max(0, boltCount)
        var changed = group
        changed.expectedCount = count
        if changed.installations.count > count {
            changed.installations.removeLast(changed.installations.count - count)
        }
        while changed.installations.count < count {
            changed.installations.append(FastenerInstallationEvidence(position: "#\(changed.installations.count + 1)"))
        }
        return changed
    }

    /// 1本の✓を入り切りしたグループを返します。
    ///
    /// 責務: 締め付け日時がなければ渡された日時を入れ、あれば消します。
    /// - Parameters:
    ///   - group: 対象のグループ。
    ///   - evidenceID: 1本の記録のID。
    ///   - date: ✓を付ける日時。
    /// - Returns: 更新したグループ。IDがなければそのまま返します。
    static func toggled(_ group: MaintenanceFastenerGroup, evidenceID: UUID, at date: Date) -> MaintenanceFastenerGroup {
        updated(group, evidenceID: evidenceID) { $0.tightenedAt = $0.tightenedAt == nil ? date : nil }
    }

    /// 1本の写真の紐づけを入り切りしたグループを返します。
    ///
    /// 責務: 写真IDがなければ末尾に足し、あれば外します。
    /// - Parameters:
    ///   - group: 対象のグループ。
    ///   - evidenceID: 1本の記録のID。
    ///   - photoID: 写真のID。
    /// - Returns: 更新したグループ。IDがなければそのまま返します。
    static func photoToggled(_ group: MaintenanceFastenerGroup, evidenceID: UUID, photoID: UUID) -> MaintenanceFastenerGroup {
        updated(group, evidenceID: evidenceID) { evidence in
            if let index = evidence.photoIDs.firstIndex(of: photoID) {
                evidence.photoIDs.remove(at: index)
            } else {
                evidence.photoIDs.append(photoID)
            }
        }
    }

    /// 同じIDの1本を渡された内容で置き換えたグループを返します。
    ///
    /// 責務: 位置・実測トルク・工具などの編集結果を、チェックリストの該当の1本へ反映します。
    /// - Parameters:
    ///   - group: 対象のグループ。
    ///   - evidence: 置き換える内容。
    /// - Returns: 更新したグループ。IDがなければそのまま返します。
    static func replacing(_ group: MaintenanceFastenerGroup, evidence: FastenerInstallationEvidence) -> MaintenanceFastenerGroup {
        updated(group, evidenceID: evidence.id) { $0 = evidence }
    }

    /// グループの進み具合と警告の有無を求めます。
    ///
    /// 責務: ✓の数と、回収本数の不足・不一致を判定します。
    /// - Parameter group: 対象のグループ。
    /// - Returns: 状態。
    static func status(of group: MaintenanceFastenerGroup) -> MaintenanceFastenerGroupStatus {
        let total = group.installations.count
        let checked = group.installations.filter { $0.tightenedAt != nil }.count
        return MaintenanceFastenerGroupStatus(
            total: total,
            checked: checked,
            removalShortage: group.expectedCount.map { group.removedCount < $0 } ?? false,
            countMismatch: group.removedCount > 0 && group.removedCount != total,
            isComplete: total > 0 && checked == total
        )
    }

    /// 指定の1本だけを書き換えたグループを返します。
    private static func updated(
        _ group: MaintenanceFastenerGroup,
        evidenceID: UUID,
        change: (inout FastenerInstallationEvidence) -> Void
    ) -> MaintenanceFastenerGroup {
        guard let index = group.installations.firstIndex(where: { $0.id == evidenceID }) else { return group }
        var changed = group
        change(&changed.installations[index])
        return changed
    }
}
