import Foundation
import GRDB
import ZD8Domain

/// GRDBへ保存する接続セッションの永続化表現です。
struct ConnectionSessionRecord: Codable, FetchableRecord, PersistableRecord {
    /// 接続セッションテーブル名です。
    static let databaseTableName = "connection_sessions"

    /// セッションUUIDの文字列表現です。
    let id: String
    /// Appleアカウント識別子です。
    let accountIdentifier: String
    /// 開始日時です。
    let startedAt: Date
    /// 終了日時です。
    let endedAt: Date?
    /// 終了原因の安定文字列表現です。
    let endReason: String?
    /// ユーザーが確認した停止種別の安定文字列表現です。
    let stopReviewDecision: String?
    /// 関連付けた登録車両UUIDの文字列表現です。
    let vehicleID: String?
    /// 接続時点の車両名称です。
    let vehicleName: String?
    /// 接続時点の車両代表識別値です。
    let vehicleDisplayIdentifier: String?
    /// 接続車両情報の最終更新日時です。
    let vehicleUpdatedAt: Date?
    /// 車両更新等のメタデータをCloudKitへ再公開待ちかどうかです。
    let metadataPendingPublish: Bool
    /// 車両未確定のまま観測したVINです。
    let observedVIN: String?
    /// ログ取得元Appleプラットフォームの安定文字列表現です。
    let acquisitionPlatform: String?
    /// ログ取得時のユーザー向け端末名です。
    let acquisitionDeviceName: String?
    /// セッション内で最初に取得した累積走行距離です。
    let startingOdometerKilometers: Double?
    /// セッション内で最後に取得した累積走行距離です。
    let endingOdometerKilometers: Double?
    /// 車種専用累積距離PIDの適用型式です。
    let distanceSourceModelCode: String?
    /// セッションへ記録されたRaw応答件数です。
    let rawRecordCount: Int64
    /// Raw応答Payloadの合計バイト数です。
    let rawByteCount: Int64
    /// 現在端末のRawログ保管状態です。
    let localRawState: String
    /// CloudKit転送状態です。
    let cloudSyncState: String
    /// 転送PayloadのSHA-256です。
    let manifestDigest: String?
    /// 取り込んだMacの安定インストール識別子です。
    let macImportedDeviceID: String?
    /// 取り込んだMacの表示名です。
    let macImportedDeviceName: String?
    /// Mac取込検証日時です。
    let macImportedAt: Date?
    /// Macが検証したManifestのSHA-256です。
    let macImportedManifestDigest: String?
    /// 現在端末でRawログを最後に閲覧可能状態へした日時です。
    let rawLastAccessedAt: Date?
    /// セッション中の最高エンジン回転数（rpm）です。
    let maxRPM: Double?
    /// セッション中の最高車速（km/h）です。
    let maxSpeedKilometersPerHour: Double?
    /// セッション中の最高エンジン油温（°C）です。
    let maxOilTemperatureCelsius: Double?
    /// セッション中の最高冷却水温（°C）です。
    let maxCoolantTemperatureCelsius: Double?
    /// 走行KPIを集計確定した日時です。未集計時は `nil` です。
    let drivingKPIComputedAt: Date?
    /// 取得負荷要約: 完了バッチの有効経過時間（秒）です。
    let acquisitionLoadValidElapsedSeconds: Double?
    /// 取得負荷要約: 完了バッチ件数です。
    let acquisitionLoadCompletedBatchCount: Int?
    /// 取得負荷要約: 1周回あたりの平均所要時間（秒）です。
    let acquisitionLoadAverageRoundDurationSeconds: Double?
    /// 取得負荷要約: 実測高頻度更新レート（Hz）です。
    let acquisitionLoadEffectiveStandardHighRateHz: Double?
    /// 取得負荷要約: 拡張CANヘッダー付きPIDの有無です。
    let acquisitionLoadHasExtendedHeaderPID: Bool?
    /// 取得負荷要約: 有効収集PID総数です。
    let acquisitionLoadActivePIDCount: Int?
    /// 取得負荷要約: 高頻度PID件数です。
    let acquisitionLoadHighFrequencyPIDCount: Int?
    /// 取得負荷要約: 実測レート低下・高負荷判定フラグです。
    let acquisitionLoadIsRateDegradedOrHighLoad: Bool?
    /// 取得負荷要約: Rawログからの事後推定値であるかどうかです。
    let acquisitionLoadIsEstimatedFromRawLogs: Bool?
    /// 拡張PID転送形式v3が必要なセッションかどうかです。
    let requiresExtendedPIDFormat: Bool

    /// DomainセッションをGRDB保存値へ変換します。
    ///
    /// 責務: 1件のDomain接続セッションを列指向の永続化表現へ変換します。
    /// - Parameters:
    ///   - session: 永続化するDomainセッション。
    ///   - metadataPendingPublish: メタデータ再公開待ちフラグ。既定値は `false`。
    init(session: ConnectionSession, metadataPendingPublish: Bool = false) {
        id = session.id.rawValue.uuidString.lowercased()
        accountIdentifier = session.accountIdentifier
        startedAt = session.startedAt
        endedAt = session.endedAt
        endReason = session.endReason?.rawValue
        stopReviewDecision = session.stopReviewDecision?.rawValue
        vehicleID = session.vehicle?.id.rawValue.uuidString.lowercased()
        vehicleName = session.vehicle?.name
        vehicleDisplayIdentifier = session.vehicle?.displayIdentifier
        vehicleUpdatedAt = session.vehicleUpdatedAt
        self.metadataPendingPublish = metadataPendingPublish
        observedVIN = session.observedVIN
        acquisitionPlatform = session.acquisitionDevice?.platform.rawValue
        acquisitionDeviceName = session.acquisitionDevice?.name
        startingOdometerKilometers = session.startingOdometerKilometers
        endingOdometerKilometers = session.endingOdometerKilometers
        distanceSourceModelCode = session.distanceSourceModelCode
        rawRecordCount = session.rawLogSummary.recordCount
        rawByteCount = session.rawLogSummary.byteCount
        localRawState = session.rawLogSummary.localState.rawValue
        cloudSyncState = session.rawLogSummary.cloudState.rawValue
        manifestDigest = session.rawLogSummary.manifestDigest
        macImportedDeviceID = session.rawLogSummary.macImportReceipt?.deviceID
        macImportedDeviceName = session.rawLogSummary.macImportReceipt?.deviceName
        macImportedAt = session.rawLogSummary.macImportReceipt?.importedAt
        macImportedManifestDigest = session.rawLogSummary.macImportReceipt?.manifestDigest
        rawLastAccessedAt = session.rawLogSummary.lastAccessedAt
        maxRPM = ConnectionSessionDrivingKPI.normalizedMetricValue(session.drivingKPI?.maxRPM)
        maxSpeedKilometersPerHour = ConnectionSessionDrivingKPI.normalizedMetricValue(session.drivingKPI?.maxSpeedKilometersPerHour)
        maxOilTemperatureCelsius = ConnectionSessionDrivingKPI.normalizedMetricValue(session.drivingKPI?.maxOilTemperatureCelsius)
        maxCoolantTemperatureCelsius = ConnectionSessionDrivingKPI.normalizedMetricValue(session.drivingKPI?.maxCoolantTemperatureCelsius)
        drivingKPIComputedAt = session.drivingKPI?.computedAt
        let load = session.acquisitionLoadSummary
        acquisitionLoadValidElapsedSeconds = Self.nonNegativeFinite(load?.validElapsedSeconds)
        acquisitionLoadCompletedBatchCount = Self.nonNegativeInt(load?.completedBatchCount)
        acquisitionLoadAverageRoundDurationSeconds = Self.nonNegativeFinite(load?.averageRoundDurationSeconds)
        acquisitionLoadEffectiveStandardHighRateHz = Self.nonNegativeFinite(load?.effectiveStandardHighRateHz)
        acquisitionLoadHasExtendedHeaderPID = load?.hasExtendedHeaderPID
        acquisitionLoadActivePIDCount = Self.nonNegativeInt(load?.activePIDCount)
        acquisitionLoadHighFrequencyPIDCount = Self.nonNegativeInt(load?.highFrequencyPIDCount)
        acquisitionLoadIsRateDegradedOrHighLoad = load?.isRateDegradedOrHighLoad
        acquisitionLoadIsEstimatedFromRawLogs = load?.isEstimatedFromRawLogs
        requiresExtendedPIDFormat = session.requiresExtendedPIDFormat
    }

    /// 永続化済み列からDomainセッションを復元します。
    ///
    /// 責務: 1件の検証済みGRDBレコードをDomain接続セッションへ復元します。
    /// - Returns: 復元できた接続セッション。不正な識別値または終了原因の場合は `nil`。
    func makeDomainSession() -> ConnectionSession? {
        guard let sessionUUID = UUID(uuidString: id),
              let localState = ConnectionSessionLocalRawState(rawValue: localRawState),
              let cloudState = ConnectionSessionCloudSyncState(rawValue: cloudSyncState),
              let reason = decodedEndReason(),
              let decision = decodedStopReviewDecision() else {
            return nil
        }
        var session = ConnectionSession(
            id: ConnectionSessionID(rawValue: sessionUUID),
            accountIdentifier: accountIdentifier,
            startedAt: startedAt,
            vehicle: decodedVehicle,
            acquisitionDevice: acquisitionDevice,
            observedVIN: observedVIN,
            vehicleUpdatedAt: vehicleUpdatedAt,
            drivingKPI: decodedDrivingKPI,
            acquisitionLoadSummary: decodedAcquisitionLoadSummary,
            requiresExtendedPIDFormat: requiresExtendedPIDFormat
        )
        session.endedAt = endedAt
        session.endReason = reason
        session.stopReviewDecision = decision
        session.startingOdometerKilometers = startingOdometerKilometers
        session.endingOdometerKilometers = endingOdometerKilometers
        session.distanceSourceModelCode = distanceSourceModelCode
        session.rawLogSummary = makeRawLogSummary(localState: localState, cloudState: cloudState)
        return session
    }

    /// 保存済み列から走行KPIを復元します。
    ///
    /// 責務: `drivingKPIComputedAt` が存在する集計済みレコードだけを `ConnectionSessionDrivingKPI` へ変換します。
    /// - Returns: 集計済みの走行KPI。未集計時は `nil`。
    private var decodedDrivingKPI: ConnectionSessionDrivingKPI? {
        guard let drivingKPIComputedAt else { return nil }
        return ConnectionSessionDrivingKPI(
            maxRPM: maxRPM,
            maxSpeedKilometersPerHour: maxSpeedKilometersPerHour,
            maxOilTemperatureCelsius: maxOilTemperatureCelsius,
            maxCoolantTemperatureCelsius: maxCoolantTemperatureCelsius,
            computedAt: drivingKPIComputedAt
        )
    }

    /// 保存済み列からローカル専用の取得負荷要約を復元します。
    ///
    /// 責務: 必須6列がすべて揃って非負かつ有限な場合のみ `ConnectionSessionAcquisitionLoadSummary` を復元し、未記録時は `nil` を返します。
    /// - Returns: 復元できた取得負荷要約。未集計または欠落時は `nil`。
    private var decodedAcquisitionLoadSummary: ConnectionSessionAcquisitionLoadSummary? {
        guard let validElapsed = Self.nonNegativeFinite(acquisitionLoadValidElapsedSeconds),
              let completedBatchCount = Self.nonNegativeInt(acquisitionLoadCompletedBatchCount),
              let hasExtendedHeader = acquisitionLoadHasExtendedHeaderPID,
              let activePIDCount = Self.nonNegativeInt(acquisitionLoadActivePIDCount),
              let highFrequencyPIDCount = Self.nonNegativeInt(acquisitionLoadHighFrequencyPIDCount),
              let isDegraded = acquisitionLoadIsRateDegradedOrHighLoad else {
            return nil
        }
        return ConnectionSessionAcquisitionLoadSummary(
            validElapsedSeconds: validElapsed,
            completedBatchCount: completedBatchCount,
            averageRoundDurationSeconds: Self.nonNegativeFinite(acquisitionLoadAverageRoundDurationSeconds),
            effectiveStandardHighRateHz: Self.nonNegativeFinite(acquisitionLoadEffectiveStandardHighRateHz),
            hasExtendedHeaderPID: hasExtendedHeader,
            activePIDCount: activePIDCount,
            highFrequencyPIDCount: highFrequencyPIDCount,
            isRateDegradedOrHighLoad: isDegraded,
            isEstimatedFromRawLogs: acquisitionLoadIsEstimatedFromRawLogs ?? false
        )
    }

    /// 有限かつ非負の浮動小数値を返します。
    ///
    /// 責務: `nil`・非有限・負数をすべて `nil` へ正規化します。
    private static func nonNegativeFinite(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    /// 非負の整数値を返します。
    ///
    /// 責務: `nil` または負数を `nil` へ正規化します。
    private static func nonNegativeInt(_ value: Int?) -> Int? {
        guard let value, value >= 0 else { return nil }
        return value
    }

    /// 保存済み終了原因列を復元します。
    ///
    /// 責務: 任意の終了原因文字列を検証し、未設定は `.some(nil)`、不正値は `nil` として返します。
    /// - Returns: 検証済みの任意終了原因。不正な列挙値の場合は `nil`。
    private func decodedEndReason() -> ConnectionSessionEndReason?? {
        guard let endReason else { return .some(nil) }
        guard let decoded = ConnectionSessionEndReason(rawValue: endReason) else { return nil }
        return .some(decoded)
    }

    /// 保存済み停止確認結果列を復元します。
    ///
    /// 責務: 任意の停止確認文字列を検証し、未設定は `.some(nil)`、不正値は `nil` として返します。
    /// - Returns: 検証済みの任意停止確認結果。不正な列挙値の場合は `nil`。
    private func decodedStopReviewDecision() -> ConnectionSessionStopReviewDecision?? {
        guard let stopReviewDecision else { return .some(nil) }
        guard let decoded = ConnectionSessionStopReviewDecision(rawValue: stopReviewDecision) else { return nil }
        return .some(decoded)
    }

    /// 保存済み列から接続車両スナップショットを復元します。
    ///
    /// 責務: 車両UUID・名称・識別子の3列が揃って有効な場合に `ConnectionSessionVehicle` へ変換します。
    /// - Returns: 有効な登録車両スナップショット。未設定または不完全な場合は `nil`。
    private var decodedVehicle: ConnectionSessionVehicle? {
        guard let vehicleID,
              let vehicleName,
              let vehicleDisplayIdentifier,
              let vehicleUUID = UUID(uuidString: vehicleID) else {
            return nil
        }
        return ConnectionSessionVehicle(
            id: VehicleID(rawValue: vehicleUUID),
            name: vehicleName,
            displayIdentifier: vehicleDisplayIdentifier
        )
    }

    /// 保存済み列からRawログ概要を構築します。
    ///
    /// 責務: ローカル/クラウド状態と件数・Mac受領証を `ConnectionSessionRawLogSummary` へまとめます。
    /// - Parameters:
    ///   - localState: 復元済みのローカル保管状態。
    ///   - cloudState: 復元済みのCloudKit転送状態。
    /// - Returns: 構築したRawログ概要。
    private func makeRawLogSummary(
        localState: ConnectionSessionLocalRawState,
        cloudState: ConnectionSessionCloudSyncState
    ) -> ConnectionSessionRawLogSummary {
        ConnectionSessionRawLogSummary(
            recordCount: rawRecordCount,
            byteCount: rawByteCount,
            localState: localState,
            cloudState: cloudState,
            manifestDigest: manifestDigest,
            macImportReceipt: decodedMacImportReceipt,
            lastAccessedAt: rawLastAccessedAt
        )
    }

    /// 保存済み列からMac取込受領証を復元します。
    ///
    /// 責務: 4列すべてが揃っている場合にのみ `ConnectionSessionMacImportReceipt` を生成します。
    /// - Returns: 完全な受領証情報。欠落がある場合は `nil`。
    private var decodedMacImportReceipt: ConnectionSessionMacImportReceipt? {
        guard let macImportedDeviceID,
              let macImportedDeviceName,
              let macImportedAt,
              let macImportedManifestDigest else {
            return nil
        }
        return ConnectionSessionMacImportReceipt(
            deviceID: macImportedDeviceID,
            deviceName: macImportedDeviceName,
            importedAt: macImportedAt,
            manifestDigest: macImportedManifestDigest
        )
    }

    /// 保存済み列から取得元端末スナップショットを復元します。
    ///
    /// 責務: 取得元端末の任意列を有効なプラットフォームと端末名の組へ変換します。
    /// - Returns: 両方の列が有効な場合の取得元端末。旧レコードまたは不完全な列では `nil`。
    private var acquisitionDevice: ConnectionSessionAcquisitionDevice? {
        guard let acquisitionPlatform,
              let platform = ConnectionSessionAcquisitionPlatform(rawValue: acquisitionPlatform),
              let acquisitionDeviceName,
              !acquisitionDeviceName.isEmpty else { return nil }
        return ConnectionSessionAcquisitionDevice(platform: platform, name: acquisitionDeviceName)
    }
}
