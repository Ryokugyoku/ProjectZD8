import Foundation
import ZD8Domain

/// iOSとmacOSの組み立てが共通のルート組み立てへ提供する、OS固有の生成手順です。
///
/// `ApplicationRootAssembly` はこの手順だけを呼び、モデル間の配線をOSごとにコピーせず1か所で行います。
@MainActor
protocol ApplicationPlatformComposing {
    /// 取得区間を通知する匿名計測境界を生成します。
    ///
    /// 責務: OSの計測境界を1件生成します。
    /// - Returns: 取得区間を通知する匿名計測境界。
    static func makeAcquisitionPerformanceEventPort() -> any AcquisitionPerformanceEventPort

    /// 接続セッションの端末間同期を生成します。
    ///
    /// 責務: OSの同期経路を接続セッションの保存先へ結び付けます。
    /// - Parameter storage: 接続セッション・Rawログ・削除の保存先。
    /// - Returns: 接続セッションの同期ユースケース。
    static func makeConnectionSessionSynchronization(
        storage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository & ConnectionSessionErasureRepository
    ) -> SynchronizeConnectionSessionsUseCase

    /// 手動アップロード時の位置軌跡送信と未送信セッションID照会の依存関係を生成します。
    ///
    /// 責務: iOSでは単一軌跡送信と未送信ID照会を返し、macOSではどちらも `nil` を返します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - sessionErasureRepository: 他端末削除済み検出時にローカル整合を行う削除境界。
    /// - Returns: 単一軌跡送信処理と未送信ID照会処理の組。
    static func makeConnectionHistoryLocationTrackSync(
        database: ApplicationDatabaseConnection,
        sessionErasureRepository: any ConnectionSessionErasureRepository
    ) -> (
        upload: (@MainActor (ConnectionSessionID, String) async throws -> Void)?,
        loadPendingSessionIDs: (@MainActor (String) throws -> Set<ConnectionSessionID>)?
    )

    /// PID定義の保存先を生成します。
    ///
    /// 責務: 製品DB接続からPID定義の保存先を1件生成します。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: PID定義の保存先。
    static func makeOBDPIDDefinitionRepository(database: ApplicationDatabaseConnection) -> any OBDPIDDefinitionRepository

    /// 新しいセッションへ固定する現在端末情報を生成します。
    ///
    /// 責務: OSの端末情報を1件生成します。
    /// - Returns: 現在端末情報。
    static func makeConnectionSessionAcquisitionDevice() -> ConnectionSessionAcquisitionDevice

    /// PID継続取得のモデルを生成します。
    ///
    /// 責務: OSのPID取得境界と共通の取得記録をLiveTelemetryモデルへ結び付けます。
    /// - Parameters:
    ///   - database: 製品DB接続。
    ///   - connectionSessionStorage: 接続session・取得証拠・チャンク・区間・欠損の保存先。
    ///   - activeSessionID: 現在Logging sessionの識別子を返す境界。
    ///   - performanceEvents: 取得区間を通知する匿名計測境界。
    ///   - sessionDidEnd: PID取得終了原因と終了時刻をLoggingへ通知する処理。
    ///   - distanceDidChange: 取得元付き累積距離をLoggingへ通知する処理。
    ///   - collectsExperimentalPIDs: 対象車両が実験的PIDを収集するかどうかを返す境界。
    /// - Returns: PID継続取得のモデル。
    static func makeLiveTelemetryModel(
        database: ApplicationDatabaseConnection,
        connectionSessionStorage: ConnectionSessionStorageDependencies,
        activeSessionID: @escaping @Sendable () async -> ConnectionSessionID?,
        performanceEvents: any AcquisitionPerformanceEventPort,
        sessionDidEnd: @escaping @MainActor (ConnectionSessionEndReason, Date?) -> Void,
        distanceDidChange: @escaping @MainActor (ConnectionSessionDistanceObservation) -> Void,
        collectsExperimentalPIDs: @escaping @MainActor (VehicleID) async throws -> Bool
    ) -> LiveTelemetryModel

    /// 車両永続化境界を生成します。
    ///
    /// 責務: プロセス内で共有する車両 Repository（旧キャッシュ移行ラッパー付き）を1件生成します。
    /// - Parameter database: プロセス内で共有する製品DB接続。
    /// - Returns: 車両 Repository。
    static func makeLocalVehicleRepository(database: ApplicationDatabaseConnection) -> any VehicleRepository

    /// 車両管理のモデルを生成します。
    ///
    /// 責務: OS の車両識別・同期境界・カスケード削除を車両管理モデルへ結び付けます。
    /// - Parameters:
    ///   - database: 製品 DB 接続。
    ///   - vehicleRepository: プロセス内で共有する車両 Repository。
    ///   - connectionSessionRepository: 車両別ログ集計と車両削除に使う接続履歴の保存先。
    ///   - localeProvider: 諸元検索・OCR 構造化抽出へ渡す現在アカウント言語ロケールの提供クロージャ。
    ///   - isReprobeConnectionActive: 手動 PID 再プローブ開始前に記録中・接続中を判定するガードクロージャ。
    ///   - performSynchronizedHistoryOperation: 車両削除に伴うセッション削除を履歴同期と直列化して実行する処理。
    ///   - vehicleSessionsDidDelete: 車両関連セッション削除後に履歴表示へ再読込を通知する処理。
    ///   - vehicleMaintenanceDidDelete: 車両関連整備記録削除後に整備表示へ再読込を通知する処理。
    ///   - connectionVehicleDidResolve: 登録済み車両の接続開始を通知する処理。
    ///   - unregisteredConnectionDidStart: 未登録車両の接続開始を通知する処理。
    ///   - unregisteredConnectionVehicleDidRegister: 車両なしの接続中に登録された車両を通知する処理。
    ///   - registeredVehicleDidUpdate: 接続中の登録済み車両が編集更新された時に通知する処理。
    ///   - vehicleDidRegister: 新規登録した車両とアカウント識別子を通知する処理。
    ///   - connectionIdentificationWillBegin: 接続のための車両識別を始める直前に呼ぶ処理。
    ///   - connectionIdentificationDidEnd: 接続のための車両識別が終わった時に呼ぶ処理。
    /// - Returns: 車両管理のモデル。
    static func makeVehicleManagementModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionRepository: any ConnectionSessionRepository & ConnectionSessionErasureRepository,
        localeProvider: @escaping @Sendable () -> Locale,
        isReprobeConnectionActive: @escaping @MainActor () -> Bool,
        performSynchronizedHistoryOperation: @escaping @MainActor (@escaping @MainActor () async throws -> Void) async throws -> Void,
        vehicleSessionsDidDelete: @escaping @MainActor () -> Void,
        vehicleMaintenanceDidDelete: @escaping @MainActor () -> Void,
        connectionVehicleDidResolve: @escaping @MainActor (VehicleProfile, OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void,
        unregisteredConnectionDidStart: @escaping @MainActor (OBDConnectionEndpoint, VehicleIdentificationSnapshot) -> Void,
        unregisteredConnectionVehicleDidRegister: @escaping @MainActor (VehicleProfile) -> Void,
        registeredVehicleDidUpdate: @escaping @MainActor (VehicleProfile) -> Void,
        vehicleDidRegister: @escaping @MainActor (VehicleProfile, String) throws -> Void,
        connectionIdentificationWillBegin: @escaping @MainActor () -> Void,
        connectionIdentificationDidEnd: @escaping @MainActor () -> Void
    ) -> VehicleManagementModel

    /// 整備のモデルを生成します。
    ///
    /// 責務: OSの整備保存・同期を整備モデルへ結び付けます。
    /// - Parameter database: 製品DB接続。
    /// - Returns: 整備のモデル。
    static func makeMaintenanceModel(database: ApplicationDatabaseConnection) -> MaintenanceModel

    /// 認証セッションのモデルを生成します。
    ///
    /// 責務: OSのサインイン・資格復元・アカウント削除の境界を認証モデルへ結び付けます。
    /// - Parameters:
    ///   - database: 製品DB接続。
    ///   - vehicleRepository: プロセス内で共有する車両 Repository。
    ///   - connectionSessionStorage: アカウント削除時に接続セッションを消す保存先。
    /// - Returns: 認証セッションのモデル。
    static func makeAuthenticationSessionModel(
        database: ApplicationDatabaseConnection,
        vehicleRepository: any VehicleRepository,
        connectionSessionStorage: any AccountConnectionSessionErasureRepository
    ) -> AuthenticationSessionModel

    /// アカウント設定のモデルを生成します。
    ///
    /// 責務: OSの設定保存・同期をアカウント設定モデルへ結び付けます。
    /// - Returns: アカウント設定のモデル。
    static func makeAccountSettingsModel() -> AccountSettingsModel

    /// 走行ルート記録に使うOSごとの部品を生成します。
    ///
    /// 責務: OSの位置情報の許可・取得元・設定の保存先・前面判定を1組にまとめます。
    /// - Returns: 走行ルート記録の部品一式。
    static func makeSessionLocationPlatformComponents() -> SessionLocationPlatformComponents
}

extension ApplicationPlatformComposing {
    /// 実験的PID収集境界を既定値（常に `false`）としてPID継続取得のモデルを生成します。
    ///
    /// 責務: `collectsExperimentalPIDs` を未指定の呼び出し元から7引数版の `makeLiveTelemetryModel` へ中継します。
    /// - Parameters:
    ///   - database: 製品DB接続。
    ///   - connectionSessionStorage: 接続session・取得証拠・チャンク・区間・欠損の保存先。
    ///   - activeSessionID: 現在Logging sessionの識別子を返す境界。
    ///   - performanceEvents: 取得区間を通知する匿名計測境界。
    ///   - sessionDidEnd: PID取得終了原因と終了時刻をLoggingへ通知する処理。
    ///   - distanceDidChange: 取得元付き累積距離をLoggingへ通知する処理。
    /// - Returns: PID継続取得のモデル。
    static func makeLiveTelemetryModel(
        database: ApplicationDatabaseConnection,
        connectionSessionStorage: ConnectionSessionStorageDependencies,
        activeSessionID: @escaping @Sendable () async -> ConnectionSessionID?,
        performanceEvents: any AcquisitionPerformanceEventPort,
        sessionDidEnd: @escaping @MainActor (ConnectionSessionEndReason, Date?) -> Void,
        distanceDidChange: @escaping @MainActor (ConnectionSessionDistanceObservation) -> Void
    ) -> LiveTelemetryModel {
        makeLiveTelemetryModel(
            database: database,
            connectionSessionStorage: connectionSessionStorage,
            activeSessionID: activeSessionID,
            performanceEvents: performanceEvents,
            sessionDidEnd: sessionDidEnd,
            distanceDidChange: distanceDidChange,
            collectsExperimentalPIDs: { _ in false }
        )
    }
}
