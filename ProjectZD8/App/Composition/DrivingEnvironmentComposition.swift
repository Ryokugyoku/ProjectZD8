import Foundation
import ZD8Domain

/// 走行環境（WeatherKit 気象取得・空間格子キャッシュ・GRDB/CloudKit 永続化）の依存関係を組み立てます。
///
/// `LocalWeatherGridCache` はプロセス単一インスタンスを共有し、WeatherKit 取得とアカウント削除消去の双方が参照します。
@MainActor
enum DrivingEnvironmentComposition {
    /// プロセス全体で共有する約 5 km × 1 時間格子のローカル気象キャッシュです。
    static let sharedWeatherGridCache = LocalWeatherGridCache()

    /// 走行終了後処理および手動取得で使用する取得ユースケースを生成します。
    ///
    /// 責務: GRDB・CloudKit・WeatherKit プロバイダ・軌跡ポート・設定ポート・削除確認ポートを結合します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品 DB 接続。
    ///   - synchronizationCoordinator: 削除停止ゲート状態を共有する同期コーディネータ。省略時は判定しません。
    ///   - isAccountDeletionActive: アカウント削除または遠隔失効が進行中かを返す処理。省略時は遠隔削除印を確認します。
    /// - Returns: 走行環境データの取得・復元・バッチ同期ユースケース。
    static func makeFetchUseCase(
        database: ApplicationDatabaseConnection,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator? = nil,
        isAccountDeletionActive: @escaping @Sendable (String) async -> Bool = { accountIdentifier in
            await isRemoteAccountDeleted(accountIdentifier)
        }
    ) -> FetchSessionDrivingEnvironmentUseCase {
        let combinedDeletionCheck: @Sendable (String) async -> Bool = { accountIdentifier in
            if let synchronizationCoordinator {
                let isCoordinatorSuspended = await MainActor.run {
                    synchronizationCoordinator.isSuspended
                }
                if isCoordinatorSuspended {
                    return true
                }
            }
            return await isAccountDeletionActive(accountIdentifier)
        }
        let repository = ProductDatabaseRepositoryFactory().makeDrivingEnvironmentSnapshotRepository(database: database)
        let remoteStore = CloudKitDrivingEnvironmentSnapshotRepository()
        let weatherProvider = WeatherKitDrivingEnvironmentProvider(cache: sharedWeatherGridCache)
        let locationTrackPort = DrivingEnvironmentLocationTrackAdapter(database: database)
        let settingsPort = DrivingEnvironmentSettingsAdapter()
        let deletionPort = DrivingEnvironmentSessionDeletionAdapter(
            isAccountDeletionActiveHandler: combinedDeletionCheck
        )
        return FetchSessionDrivingEnvironmentUseCase(
            repository: repository,
            remoteStore: remoteStore,
            weatherProvider: weatherProvider,
            locationTrackPort: locationTrackPort,
            settingsPort: settingsPort,
            deletionPort: deletionPort
        )
    }

    /// 解析画面向けの狭い走行環境ポート（重複排除・キャンセル分離付き）を生成します。
    ///
    /// 責務: 取得ユースケースを `LoadSessionDrivingEnvironmentUseCase` へ包み、`SessionEnvironmentWeatherPort` として返します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品 DB 接続。
    ///   - synchronizationCoordinator: 削除停止ゲート状態を共有する同期コーディネータ。省略時は判定しません。
    ///   - isAccountDeletionActive: アカウント削除または遠隔失効が進行中かを返す処理。省略時は遠隔削除印を確認します。
    /// - Returns: `Analysis` Feature へ注入する走行環境ポート。
    static func makeSessionWeatherPort(
        database: ApplicationDatabaseConnection,
        synchronizationCoordinator: LogHistoryCloudSynchronizationCoordinator? = nil,
        isAccountDeletionActive: @escaping @Sendable (String) async -> Bool = { accountIdentifier in
            await isRemoteAccountDeleted(accountIdentifier)
        }
    ) -> any SessionEnvironmentWeatherPort {
        let fetchUseCase = makeFetchUseCase(
            database: database,
            synchronizationCoordinator: synchronizationCoordinator,
            isAccountDeletionActive: isAccountDeletionActive
        )
        return LoadSessionDrivingEnvironmentUseCase(fetchUseCase: fetchUseCase)
    }

    /// 遠隔のアカウント削除印を確認し、削除済みであれば `true` を返します。
    ///
    /// 責務: 削除印が存在する場合のみ `true` を返し、オフライン等で照会不能な場合はローカル閲覧を妨げないよう `false` を返します。
    /// - Parameter accountIdentifier: 確認対象のアカウント識別子。
    /// - Returns: アカウント削除印が確認できた場合は `true`。
    static func isRemoteAccountDeleted(_ accountIdentifier: String) async -> Bool {
        do {
            try await AccountDeletionMarkerComposition.check(accountIdentifier)
            return false
        } catch AccountDeletionMarkerError.accountDeleted {
            return true
        } catch {
            return false
        }
    }
}

/// `LoadConnectionSessionLocationTrackUseCase` を `DrivingEnvironmentLocationTrackPort` へ橋渡しするアダプターです。
@MainActor
private final class DrivingEnvironmentLocationTrackAdapter: DrivingEnvironmentLocationTrackPort {
    /// 製品 DB 接続です。
    private let database: ApplicationDatabaseConnection

    /// 製品 DB 接続を固定して生成します。
    ///
    /// 責務: 軌跡読込ユースケースの生成に必要な DB 接続を保持します。
    /// - Parameter database: プロセス内で共有する製品 DB 接続。
    init(database: ApplicationDatabaseConnection) {
        self.database = database
    }

    /// 指定セッションの走行軌跡を `[LocationFix]` として読み込みます。
    ///
    /// 責務: 軌跡読込ユースケースを実行し、取得できたサンプル列を `LocationFix` 配列へ変換します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 位置観測列。クラウドにも軌跡が存在しない場合は空配列を返します。
    /// - Throws: 読込・復元失敗時のエラーまたは `CancellationError`。
    func loadTrack(sessionID: ConnectionSessionID, accountIdentifier: String) async throws -> [LocationFix] {
        let availability = try await loadAvailability(sessionID: sessionID, accountIdentifier: accountIdentifier)
        switch availability {
        case .available(let track, _):
            return track.samples.map(\.fix)
        case .notInCloud:
            return []
        }
    }

    /// MainActor 上で軌跡読込ユースケースを実行して利用可否を取得します。
    ///
    /// 責務: `@MainActor` な製品 DB 接続と読込ユースケースを安全に呼び出します。
    /// - Parameters:
    ///   - sessionID: 対象の接続セッション識別子。
    ///   - accountIdentifier: 所有アカウント識別子。
    /// - Returns: 走行軌跡の利用可否。
    @MainActor
    private func loadAvailability(
        sessionID: ConnectionSessionID,
        accountIdentifier: String
    ) async throws -> ConnectionSessionLocationTrackAvailability {
        let loadUseCase = ConnectionSessionLocationTrackSyncComposition.makeLoadUseCase(database: database)
        return try await loadUseCase.execute(sessionID: sessionID, accountIdentifier: accountIdentifier)
    }
}

/// `AccountSettingsUseCase` から自動気象取得設定を読み取るアダプターです。
@MainActor
private final class DrivingEnvironmentSettingsAdapter: DrivingEnvironmentSettingsPort {
    /// 共有設定ストアを参照するユースケースです。
    private let settingsUseCase = AccountSettingsUseCase(store: UbiquitousKeyValueStoreAccountSettingsStore())

    /// 指定アカウントで気象データの自動取得が有効かどうかを返します。
    ///
    /// 責務: DI 生成順に依存せず、保存済みのアカウント設定から自動気象取得フラグを直接読み出します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 自動気象取得が有効な場合は `true`。
    func isAutomaticWeatherFetchEnabled(for accountIdentifier: String) async -> Bool {
        await loadAutomaticWeatherFetchEnabled(for: accountIdentifier)
    }

    /// MainActor 上でアカウント設定の自動気象取得フラグを読み出します。
    ///
    /// 責務: `@MainActor` な設定ユースケースから最新の設定値を同期読み出しします。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 自動気象取得が有効な場合は `true`。
    @MainActor
    private func loadAutomaticWeatherFetchEnabled(for accountIdentifier: String) -> Bool {
        settingsUseCase.load(for: accountIdentifier).automaticWeatherFetchEnabled
    }
}

/// 削除済みセッション墓石とアカウント削除進行状態を照会するアダプターです。
@MainActor
private final class DrivingEnvironmentSessionDeletionAdapter: DrivingEnvironmentSessionDeletionPort {
    /// アカウント削除または遠隔失効が進行中かを判定する処理です。
    private let isAccountDeletionActiveHandler: @Sendable (String) async -> Bool

    /// 削除判定クロージャを注入して生成します。
    ///
    /// 責務: アカウント削除進行状態の照会境界を保持します。
    /// - Parameter isAccountDeletionActiveHandler: アカウント削除進行中かを返す処理。
    init(isAccountDeletionActiveHandler: @escaping @Sendable (String) async -> Bool) {
        self.isAccountDeletionActiveHandler = isAccountDeletionActiveHandler
    }

    /// 全端末間で削除済み（墓石記録済み）のセッション識別子集合を返します。
    ///
    /// 責務: CloudKit 転送リポジトリから削除墓石集合を取得します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: 削除済みセッション識別子の集合。
    /// - Throws: 照会失敗時のエラーまたは `CancellationError`。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        try await CloudKitConnectionSessionTransferRepository().deletedSessionIDs(for: accountIdentifier)
    }

    /// 指定アカウントでアカウント削除または遠隔失効が進行中かどうかを返します。
    ///
    /// 責務: 注入された判定処理を呼び出して削除・失効中かを返します。
    /// - Parameter accountIdentifier: 対象アカウント識別子。
    /// - Returns: アカウント削除または遠隔失効が進行中の場合は `true`。
    func isAccountDeletionActive(for accountIdentifier: String) async -> Bool {
        await isAccountDeletionActiveHandler(accountIdentifier)
    }
}
