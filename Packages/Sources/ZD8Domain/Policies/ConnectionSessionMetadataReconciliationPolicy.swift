import Foundation

/// CloudKit概要とローカル接続セッションの互換性検証および項目マージを行います。
nonisolated public enum ConnectionSessionMetadataReconciliationPolicy {
    /// 2件のセッションが同じ保存済み運転を表現できるかを確認します。
    ///
    /// 責務: セッション識別情報と不変メタデータ（車両を除く）が同内容転送として互換かを判定します。
    /// - Parameters:
    ///   - existing: 現在端末に保存済みのセッション。
    ///   - transferred: CloudKitから復元したセッション。
    /// - Returns: 必須情報が一致し、任意情報に矛盾がない場合は `true`。
    public static func areCompatibleArchivedMetadata(
        _ existing: ConnectionSession,
        _ transferred: ConnectionSession
    ) -> Bool {
        hasCompatibleSessionIdentity(existing, transferred)
            && hasCompatibleAcquisitionMetadata(existing, transferred)
    }

    /// 既存セッションと転送セッションのメタデータを競合解決ルールに従って統合します。
    ///
    /// 責務: 車両紐付けの決定的競合解決、停止確認の単調増加マージ、および欠落中の取得メタデータ補完を適用したセッションを返します。
    /// - Parameters:
    ///   - existing: 端末固有の保管状態と現在車両を保持する既存セッション。
    ///   - transferred: CloudKit概要から復元したセッション。
    /// - Returns: 統合後の接続セッション。
    public static func reconcile(
        existing: ConnectionSession,
        transferred: ConnectionSession
    ) -> ConnectionSession {
        var reconciled = existing
        let resolvedVehicle = reconcileVehicle(existing: existing, transferred: transferred)
        reconciled.vehicle = resolvedVehicle.vehicle
        reconciled.vehicleUpdatedAt = resolvedVehicle.vehicleUpdatedAt
        reconciled.stopReviewDecision = existing.stopReviewDecision ?? transferred.stopReviewDecision
        if reconciled.observedVIN == nil {
            reconciled.observedVIN = transferred.observedVIN
        }
        if reconciled.acquisitionDevice == nil {
            reconciled.acquisitionDevice = transferred.acquisitionDevice
        }
        if reconciled.startingOdometerKilometers == nil {
            reconciled.startingOdometerKilometers = transferred.startingOdometerKilometers
        }
        if reconciled.endingOdometerKilometers == nil {
            reconciled.endingOdometerKilometers = transferred.endingOdometerKilometers
        }
        if reconciled.distanceSourceModelCode == nil {
            reconciled.distanceSourceModelCode = transferred.distanceSourceModelCode
        }
        reconciled.drivingKPI = reconcileDrivingKPI(
            existing: existing.drivingKPI,
            transferred: transferred.drivingKPI
        )
        reconciled.requiresExtendedPIDFormat = existing.requiresExtendedPIDFormat || transferred.requiresExtendedPIDFormat
        return reconciled
    }

    /// 既存セッションと転送セッションの走行KPIを非破壊で統合します。
    ///
    /// 責務: 片方のみ集計済みの場合はその値を採用し、両方集計済みの場合は各4指標を欠落補完・算出日時を決定的に統合します。
    /// - Parameters:
    ///   - existing: ローカルに保持している走行KPI。
    ///   - transferred: CloudKit概要から取得した走行KPI。
    /// - Returns: 統合後の走行KPI。両方未集計の場合は `nil`。
    public static func reconcileDrivingKPI(
        existing: ConnectionSessionDrivingKPI?,
        transferred: ConnectionSessionDrivingKPI?
    ) -> ConnectionSessionDrivingKPI? {
        switch (existing, transferred) {
        case (.none, .none):
            nil
        case let (.some(lhs), .none):
            lhs
        case let (.none, .some(rhs)):
            rhs
        case let (.some(lhs), .some(rhs)):
            ConnectionSessionDrivingKPI(
                maxRPM: lhs.maxRPM ?? rhs.maxRPM,
                maxSpeedKilometersPerHour: lhs.maxSpeedKilometersPerHour ?? rhs.maxSpeedKilometersPerHour,
                maxOilTemperatureCelsius: lhs.maxOilTemperatureCelsius ?? rhs.maxOilTemperatureCelsius,
                maxCoolantTemperatureCelsius: lhs.maxCoolantTemperatureCelsius ?? rhs.maxCoolantTemperatureCelsius,
                computedAt: max(lhs.computedAt, rhs.computedAt)
            )
        }
    }

    /// ローカルの車両変更を既存CloudKit概要へ再公開すべきかを競合解決規則で判定します。
    ///
    /// 責務: 車両競合解決ポリシーに基づき、同等車両またはリモート優位時は `false`、ローカル優位時のみ `true` を返します。
    /// - Parameters:
    ///   - local: ローカルセッション。
    ///   - remote: CloudKit上の既存セッション概要。
    /// - Returns: CloudKitへ再公開すべき場合は `true`。
    public static func shouldPublishUpdatedVehicle(
        local: ConnectionSession,
        remote: ConnectionSession
    ) -> Bool {
        switch (local.vehicle, remote.vehicle) {
        case (.some, .none):
            return true
        case (.none, .some), (.none, .none):
            return false
        case let (.some(localVehicle), .some(remoteVehicle)):
            guard localVehicle != remoteVehicle else { return false }
            let resolved = reconcileVehicle(existing: local, transferred: remote)
            return resolved.vehicle == localVehicle
        }
    }

    /// 既存と転送の接続車両・更新日時を決定的に競合解決します。
    ///
    /// 責務: 片側未設定の保持、日時付き後付け優先、LWW、およびUUID辞書順タイブレークを適用します。
    /// - Parameters:
    ///   - existing: ローカルに保存済みの接続セッション。
    ///   - transferred: CloudKitから取得した接続セッション。
    /// - Returns: 採用する車両情報と車両更新日時の組。
    public static func reconcileVehicle(
        existing: ConnectionSession,
        transferred: ConnectionSession
    ) -> (vehicle: ConnectionSessionVehicle?, vehicleUpdatedAt: Date?) {
        switch (existing.vehicle, transferred.vehicle) {
        case let (.some(existingVehicle), .none):
            return (existingVehicle, existing.vehicleUpdatedAt)
        case let (.none, .some(transferredVehicle)):
            return (transferredVehicle, transferred.vehicleUpdatedAt)
        case (.none, .none):
            return (nil, newerOptionalDate(existing.vehicleUpdatedAt, transferred.vehicleUpdatedAt))
        case let (.some(existingVehicle), .some(transferredVehicle)):
            guard existingVehicle != transferredVehicle else {
                return (
                    existingVehicle,
                    newerOptionalDate(existing.vehicleUpdatedAt, transferred.vehicleUpdatedAt)
                )
            }
            return reconcileConflictingVehicles(
                existingVehicle: existingVehicle,
                existingUpdatedAt: existing.vehicleUpdatedAt,
                transferredVehicle: transferredVehicle,
                transferredUpdatedAt: transferred.vehicleUpdatedAt
            )
        }
    }

    /// 2件の日時がCloudKit転送Codecのミリ秒精度で一致するかを返します。
    ///
    /// 責務: ローカル日時と転送日時をミリ秒単位の同一時刻判定へ変換します。
    /// - Parameters:
    ///   - lhs: 比較対象の日時。
    ///   - rhs: 比較対象の日時。
    /// - Returns: ミリ秒丸めの浮動小数点誤差を含めて差が1ミリ秒以内の場合は `true`。
    public static func datesMatchTransferPrecision(_ lhs: Date, _ rhs: Date) -> Bool {
        abs(lhs.timeIntervalSince(rhs)) <= 0.001_001
    }

    /// 2件の任意日時が欠落状態を含めてCloudKit転送精度で一致するかを返します。
    ///
    /// 責務: 任意の2日時をミリ秒単位の同一状態判定へ変換します。
    /// - Parameters:
    ///   - lhs: 比較対象の任意日時。
    ///   - rhs: 比較対象の任意日時。
    /// - Returns: 両方欠落するか、両方の日時差がミリ秒精度の許容範囲内の場合は `true`。
    public static func optionalDatesMatchTransferPrecision(_ lhs: Date?, _ rhs: Date?) -> Bool {
        switch (lhs, rhs) {
        case let (.some(lhs), .some(rhs)):
            datesMatchTransferPrecision(lhs, rhs)
        case (.none, .none):
            true
        default:
            false
        }
    }

    /// 異なる非 `nil` 車両同士の競合を日時とUUIDタイブレークで解決します。
    ///
    /// 責務: 更新日時の有無・LWW比較・UUID辞書順タイブレークにより一意の勝者を決定します。
    /// - Parameters:
    ///   - existingVehicle: ローカル側の車両。
    ///   - existingUpdatedAt: ローカル側の車両更新日時。
    ///   - transferredVehicle: 転送側の車両。
    ///   - transferredUpdatedAt: 転送側の車両更新日時。
    /// - Returns: 採用する車両と更新日時の組。
    private static func reconcileConflictingVehicles(
        existingVehicle: ConnectionSessionVehicle,
        existingUpdatedAt: Date?,
        transferredVehicle: ConnectionSessionVehicle,
        transferredUpdatedAt: Date?
    ) -> (vehicle: ConnectionSessionVehicle?, vehicleUpdatedAt: Date?) {
        switch (existingUpdatedAt, transferredUpdatedAt) {
        case let (.some(lhsDate), .none):
            return (existingVehicle, lhsDate)
        case let (.none, .some(rhsDate)):
            return (transferredVehicle, rhsDate)
        case let (.some(lhsDate), .some(rhsDate)):
            if !datesMatchTransferPrecision(lhsDate, rhsDate) {
                return lhsDate > rhsDate
                    ? (existingVehicle, lhsDate)
                    : (transferredVehicle, rhsDate)
            }
            let winner = tieBreakVehicle(existingVehicle, transferredVehicle)
            return (winner, winner == existingVehicle ? lhsDate : rhsDate)
        case (.none, .none):
            return (tieBreakVehicle(existingVehicle, transferredVehicle), nil)
        }
    }

    /// 同時刻または日時なしの車両衝突をUUID辞書順で決定的に解決します。
    ///
    /// 責務: `vehicle.id` の小文字UUID文字列表現を辞書順比較し大きい方を返します。
    /// - Parameters:
    ///   - lhs: 比較対象の車両。
    ///   - rhs: 比較対象の車両。
    /// - Returns: 辞書順で大きい方の車両。
    private static func tieBreakVehicle(
        _ lhs: ConnectionSessionVehicle,
        _ rhs: ConnectionSessionVehicle
    ) -> ConnectionSessionVehicle {
        let lhsKey = lhs.id.rawValue.uuidString.lowercased()
        let rhsKey = rhs.id.rawValue.uuidString.lowercased()
        if lhsKey != rhsKey {
            return lhsKey > rhsKey ? lhs : rhs
        }
        if lhs.name != rhs.name {
            return lhs.name > rhs.name ? lhs : rhs
        }
        return lhs.displayIdentifier >= rhs.displayIdentifier ? lhs : rhs
    }

    /// 2つの任意日時から新しい方を返します。
    ///
    /// 責務: 片方のみ存在する場合はその日時、両方存在する場合は大きい方を返します。
    /// - Parameters:
    ///   - lhs: 比較対象の日時。
    ///   - rhs: 比較対象の日時。
    /// - Returns: より新しい日時、または両方 `nil` なら `nil`。
    private static func newerOptionalDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (.some(lhs), .some(rhs)):
            max(lhs, rhs)
        case let (.some(lhs), .none):
            lhs
        case let (.none, .some(rhs)):
            rhs
        case (.none, .none):
            nil
        }
    }

    /// セッションの不変識別情報（ID・アカウント・開始/終了日時・終了理由）の互換性を判定します。
    ///
    /// 責務: 同一セッションとみなすための必須識別項目の整合性を確認します。
    /// - Parameters:
    ///   - existing: ローカルのセッション。
    ///   - transferred: 転送側のセッション。
    /// - Returns: すべて互換であれば `true`。
    private static func hasCompatibleSessionIdentity(
        _ existing: ConnectionSession,
        _ transferred: ConnectionSession
    ) -> Bool {
        existing.id == transferred.id
            && existing.accountIdentifier == transferred.accountIdentifier
            && datesMatchTransferPrecision(existing.startedAt, transferred.startedAt)
            && optionalDatesMatchTransferPrecision(existing.endedAt, transferred.endedAt)
            && existing.endReason == transferred.endReason
    }

    /// セッションの取得時メタデータ（観測VIN・端末・走行距離・型式）の互換性を判定します。
    ///
    /// 責務: 車両を除く取得付帯情報の欠落補完可否および一致を確認します。
    /// - Parameters:
    ///   - existing: ローカルのセッション。
    ///   - transferred: 転送側のセッション。
    /// - Returns: 矛盾がなければ `true`。
    private static func hasCompatibleAcquisitionMetadata(
        _ existing: ConnectionSession,
        _ transferred: ConnectionSession
    ) -> Bool {
        observedVINsAreCompatible(existing.observedVIN, transferred.observedVIN)
            && valuesAreCompatible(existing.acquisitionDevice, transferred.acquisitionDevice)
            && valuesAreCompatible(existing.startingOdometerKilometers, transferred.startingOdometerKilometers)
            && valuesAreCompatible(existing.endingOdometerKilometers, transferred.endingOdometerKilometers)
            && valuesAreCompatible(existing.distanceSourceModelCode, transferred.distanceSourceModelCode)
    }

    /// 2件の任意値が欠落補完可能または同値かを返します。
    ///
    /// 責務: 任意の同型値2件を非破壊なメタデータ補完可否へ変換します。
    /// - Parameters:
    ///   - lhs: 現在端末の任意値。
    ///   - rhs: 転送Payloadの任意値。
    /// - Returns: 片方が欠落しているか両方が同値の場合は `true`。
    private static func valuesAreCompatible<Value: Equatable>(_ lhs: Value?, _ rhs: Value?) -> Bool {
        lhs == nil || rhs == nil || lhs == rhs
    }

    /// 2件の任意観測VINが欠落補完可能または大文字小文字を区別せず同値かを返します。
    ///
    /// 責務: ローカルと転送の観測VINをDBのNOCASE照合と同じ規則で非破壊補完可否へ変換します。
    /// - Parameters:
    ///   - lhs: 現在端末の観測VIN。
    ///   - rhs: 転送Payloadの観測VIN。
    /// - Returns: 片方が欠落しているか、両方が大文字小文字の違いを除いて同値の場合は `true`。
    private static func observedVINsAreCompatible(_ lhs: String?, _ rhs: String?) -> Bool {
        guard let lhs, let rhs else { return true }
        return lhs.lowercased() == rhs.lowercased()
    }
}
