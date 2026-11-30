import Foundation

/// 部品ごとの前回の作業から、次回の目安までの残りと段階を求めます。
nonisolated enum MaintenanceDueStatusCalculator: Sendable {
    /// 目安を持つ作業の型です。
    private static let trackedWorkTypes: Set<MaintenanceWorkType> = [.periodicReplacement, .partReplacement, .unitSwap]
    /// 距離の残りが目安の距離のこの割合以下なら「近い」とします。
    private static let soonDistanceRatio = 0.1
    /// 日数の残りがこの日数以下なら「近い」とします。
    private static let soonDays = 30

    /// 指定車両のメンテナンス状況を急ぐ順に返します。
    ///
    /// 責務: 完了済みの記録から部品ごとに最新の明細を選び、期限と残りと段階を計算します。
    /// - Parameters:
    ///   - records: 全記録。
    ///   - vehicleID: 対象の車両。
    ///   - catalog: 既定の目安を引くカタログ。
    ///   - currentOdometer: 現在の走行距離。nil なら距離は使いません。
    ///   - now: 現在日時。
    ///   - calendar: 期間と日数の計算に使うカレンダー。
    /// - Returns: 超過、近い、余裕の順に並べた状況。
    static func statuses(
        records: [MaintenanceRecord],
        vehicleID: VehicleID,
        catalog: MaintenanceCatalog,
        currentOdometer: Double?,
        now: Date,
        calendar: Calendar
    ) -> [MaintenanceDueStatus] {
        latestItems(records: records, vehicleID: vehicleID)
            .compactMap { latest in
                status(for: latest, catalog: catalog, currentOdometer: currentOdometer, now: now, calendar: calendar)
            }
            .enumerated()
            .sorted { lhs, rhs in order(lhs.element, lhs.offset, rhs.element, rhs.offset) }
            .map(\.element)
    }

    /// 部品ごとの最新の明細と、その記録の組です。
    private nonisolated struct LatestItem {
        /// 元の記録です。
        let record: MaintenanceRecord
        /// 部品の明細です。
        let item: MaintenanceWorkItem
        /// 明細の部品IDです。
        let partID: MaintenanceCatalogPartID
    }

    /// 対象の記録から部品ごとに最新の明細を選びます。
    ///
    /// 責務: 削除済みと作業中を除き、実施日時が最も新しい明細を部品ごとに1件残します。
    private static func latestItems(records: [MaintenanceRecord], vehicleID: VehicleID) -> [LatestItem] {
        var latest: [MaintenanceCatalogPartID: LatestItem] = [:]
        var order: [MaintenanceCatalogPartID] = []
        for record in records where record.vehicleID == vehicleID && record.deletedAt == nil && record.status == .completed
                && !record.isDamageReport {
            for item in record.workItems where trackedWorkTypes.contains(item.workType) {
                guard let partID = item.partID else { continue }
                if let current = latest[partID], current.record.performedAt >= record.performedAt { continue }
                if latest[partID] == nil { order.append(partID) }
                latest[partID] = LatestItem(record: record, item: item, partID: partID)
            }
        }
        return order.compactMap { latest[$0] }
    }

    /// 1部品の状況を計算します。基準がなければ nil を返します。
    ///
    /// 責務: 目安から期限と残りを求め、段階を決めます。
    private static func status(
        for latest: LatestItem,
        catalog: MaintenanceCatalog,
        currentOdometer: Double?,
        now: Date,
        calendar: Calendar
    ) -> MaintenanceDueStatus? {
        let record = latest.record
        guard let interval = latest.item.nextDue ?? catalog.part(for: latest.partID)?.defaultInterval else { return nil }
        let dueOdometer = both(interval.kilometers, record.odometerKilometers).map { $0 + $1 }
        let dueDate = interval.months.flatMap { calendar.date(byAdding: .month, value: $0, to: record.performedAt) }
        let remainingKilometers = both(dueOdometer, currentOdometer).map { $0 - $1 }
        let remainingDays = dueDate.flatMap { days(from: now, to: $0, calendar: calendar) }
        guard let level = level(
            remainingKilometers: remainingKilometers,
            remainingDays: remainingDays,
            intervalKilometers: interval.kilometers
        ) else { return nil }
        return MaintenanceDueStatus(
            partID: latest.partID,
            lastPerformedAt: record.performedAt,
            lastOdometerKilometers: record.odometerKilometers,
            dueDate: dueDate,
            dueOdometerKilometers: dueOdometer,
            remainingKilometers: remainingKilometers,
            remainingDays: remainingDays,
            level: level
        )
    }

    /// 日の境界で数えた日数差を返します。
    private static func days(from start: Date, to end: Date, calendar: Calendar) -> Int? {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day
    }

    /// 残りから段階を決めます。使える基準がなければ nil を返します。
    ///
    /// 責務: どちらかが0以下なら超過、距離が目安の10%以下か日数が30日以下なら近いと判定します。
    private static func level(
        remainingKilometers: Double?,
        remainingDays: Int?,
        intervalKilometers: Double?
    ) -> MaintenanceDueLevel? {
        guard remainingKilometers != nil || remainingDays != nil else { return nil }
        if (remainingKilometers ?? 1) <= 0 || (remainingDays ?? 1) <= 0 { return .overdue }
        let nearDistance = both(remainingKilometers, intervalKilometers).map { $0 <= $1 * soonDistanceRatio } ?? false
        let nearDate = (remainingDays ?? Int.max) <= soonDays
        return nearDistance || nearDate ? .soon : .ok
    }

    /// 段階、残り日数、元の順序で並べる比較です。
    private static func order(
        _ lhs: MaintenanceDueStatus,
        _ lhsIndex: Int,
        _ rhs: MaintenanceDueStatus,
        _ rhsIndex: Int
    ) -> Bool {
        if lhs.level != rhs.level { return lhs.level.sortRank < rhs.level.sortRank }
        if lhs.remainingDays != rhs.remainingDays {
            guard let left = lhs.remainingDays else { return false }
            guard let right = rhs.remainingDays else { return true }
            return left < right
        }
        return lhsIndex < rhsIndex
    }

    /// 2つの Optional が両方あるときだけ組にします。
    private static func both<A, B>(_ a: A?, _ b: B?) -> (A, B)? {
        guard let a, let b else { return nil }
        return (a, b)
    }
}
