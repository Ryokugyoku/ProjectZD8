import CryptoKit
import Foundation
import ZD8Domain

/// 独自PID探索・ログHex数式ラボ・コミュニティ共有の依存関係（GRDB・CloudKit・OBDサンプリング・排他ドレイン）を組み立てます。
@MainActor
enum PIDExplorerComposition {
    /// 共有製品DB接続から端末内独自PID定義の保存先を生成します。
    ///
    /// 責務: DB準備成功時は `GRDBCustomOBDPIDDefinitionRepository`、失敗時は診断記録の上 `UnavailableCustomOBDPIDDefinitionRepository` を返します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - repositoryFactory: 準備失敗時の診断出力・代替生成を行うファクトリ。
    /// - Returns: 独自PID定義の永続化境界。
    static func makeCustomOBDPIDDefinitionRepository(
        database: ApplicationDatabaseConnection,
        repositoryFactory: ProductDatabaseRepositoryFactory = .init()
    ) -> any CustomOBDPIDDefinitionRepository {
        repositoryFactory.prepare(.obdPIDDefinitions) {
            try GRDBCustomOBDPIDDefinitionRepository(databaseQueue: database.databaseQueue())
        } unavailable: {
            UnavailableCustomOBDPIDDefinitionRepository()
        }
    }

    /// 共有製品DB接続からライブ探索スナップショットの保存先を生成します。
    ///
    /// 責務: DB準備成功時は `GRDBPIDDiscoverySnapshotRepository`、失敗時は診断記録の上 `UnavailablePIDDiscoverySnapshotRepository` を返します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - repositoryFactory: 準備失敗時の診断出力・代替生成を行うファクトリ。
    /// - Returns: 探索スナップショットの永続化境界。
    static func makePIDDiscoverySnapshotRepository(
        database: ApplicationDatabaseConnection,
        repositoryFactory: ProductDatabaseRepositoryFactory = .init()
    ) -> any PIDDiscoverySnapshotRepository {
        repositoryFactory.prepare(.obdPIDDefinitions) {
            try GRDBPIDDiscoverySnapshotRepository(databaseQueue: database.databaseQueue())
        } unavailable: {
            UnavailablePIDDiscoverySnapshotRepository()
        }
    }

    /// 共有製品DB接続からコミュニティ投稿アウトボックスおよび信頼性キャッシュの保存先を生成します。
    ///
    /// 責務: DB準備成功時は `GRDBCommunityPIDCacheRepository`、失敗時は診断記録の上 `UnavailableCommunityPIDCacheRepository` を返します。
    /// - Parameters:
    ///   - database: プロセス内で共有する製品DB接続。
    ///   - repositoryFactory: 準備失敗時の診断出力・代替生成を行うファクトリ。
    /// - Returns: コミュニティキャッシュ・アウトボックスの永続化境界。
    static func makeCommunityPIDCacheRepository(
        database: ApplicationDatabaseConnection,
        repositoryFactory: ProductDatabaseRepositoryFactory = .init()
    ) -> any PIDReliabilityCacheRepository {
        repositoryFactory.prepare(.obdPIDDefinitions) {
            try GRDBCommunityPIDCacheRepository(databaseQueue: database.databaseQueue())
        } unavailable: {
            UnavailableCommunityPIDCacheRepository()
        }
    }

    /// 文字列を小文字16進 SHA-256 ダイジェストへ変換します。
    ///
    /// 責務: 投稿重複ダイジェストおよび数式ダイジェスト算出用に `CryptoKit.SHA256` 実装を提供します。
    /// - Parameter text: ハッシュ対象の UTF-8 文字列。
    /// - Returns: 小文字16進64文字の SHA-256 文字列。
    nonisolated static func sha256Hex(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    /// 探索・Raw Hex抽出・独自PID管理・コミュニティ同期を束ねた `PIDExplorerModel` を組み立てます。
    ///
    /// 責務: 新規 GRDB 3 リポジトリ・CloudKit/Unavailable リモート・ドメイン分離指紋・OBD選択サンプリング・Hex抽出・排他ガードを統合注入します。
    static func makeModel(
        database: ApplicationDatabaseConnection,
        sessionStorage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleRepository: any VehicleRepository,
        makeTransport: @escaping @MainActor @Sendable (OBDConnectionEndpoint) throws -> any OBDCommandTransport,
        localeProvider: @escaping @Sendable () -> Locale = { .autoupdatingCurrent },
        canStartDiscovery: @escaping @MainActor () -> Bool = { true },
        requestAdapterOccupancy: @escaping @MainActor (UInt64) -> Bool = { _ in true },
        releaseAdapterOccupancy: @escaping @MainActor (UInt64) -> Void = { _ in },
        isRemoteAvailable: Bool = true,
        remotePortOverride: (any CommunityPIDSubmissionRemotePort)? = nil,
        outboxDrainController: PIDExplorerOutboxDrainController? = nil,
        repositoryFactory: ProductDatabaseRepositoryFactory = .init()
    ) -> PIDExplorerModel {
        let customPIDRepository = makeCustomOBDPIDDefinitionRepository(database: database, repositoryFactory: repositoryFactory)
        let snapshotRepository = makePIDDiscoverySnapshotRepository(database: database, repositoryFactory: repositoryFactory)
        let cacheRepository = makeCommunityPIDCacheRepository(database: database, repositoryFactory: repositoryFactory)
        let baseRemotePort: any CommunityPIDSubmissionRemotePort = remotePortOverride
            ?? (isRemoteAvailable ? CloudKitCommunityPIDStore() : UnavailableCommunityPIDSubmissionRemotePort())
        let effectiveRemotePort: any CommunityPIDSubmissionRemotePort = outboxDrainController.map { controller in
            controller.wrapping(baseRemotePort)
        } ?? baseRemotePort

        let samplingPort = OBDLinkEXPIDTelemetryAdapter(makeTransport: makeTransport)
        let liveDiscovery = RunPIDLiveDiscoveryUseCase(samplingPort: samplingPort, snapshotRepository: snapshotRepository)
        let manageCustomPID = ManageCustomOBDPIDUseCase(repository: customPIDRepository)
        let fingerprintProvider: @Sendable (String) -> String = { CommunityPIDReporterFingerprint.value(for: $0) }
        let submitCommunityPID = SubmitCommunityPIDUseCase(
            customPIDRepository: customPIDRepository,
            cacheRepository: cacheRepository,
            reporterFingerprint: fingerprintProvider,
            sha256Hex: sha256Hex
        )
        let submitReliabilityReport = SubmitPIDReliabilityReportUseCase(
            cacheRepository: cacheRepository,
            reporterFingerprint: fingerprintProvider,
            sha256Hex: sha256Hex
        )
        let synchronizeCommunityPID = SynchronizeCommunityPIDUseCase(
            remotePort: effectiveRemotePort,
            cacheRepository: cacheRepository,
            customPIDRepository: customPIDRepository,
            sha256Hex: sha256Hex
        )
        let sessionHexPort = ExtractExperimentalRawHexUseCase(
            sessionRepository: sessionStorage,
            rawLogRepository: sessionStorage,
            definitionRepository: definitionRepository,
            customDefinitionRepository: customPIDRepository,
            vehicleRepository: vehicleRepository
        )
        return PIDExplorerModel(
            liveDiscovery: liveDiscovery,
            manageCustomPID: manageCustomPID,
            submitCommunityPID: submitCommunityPID,
            submitReliabilityReport: submitReliabilityReport,
            synchronizeCommunityPID: synchronizeCommunityPID,
            sessionHexPort: sessionHexPort,
            localeProvider: localeProvider,
            canStartDiscovery: canStartDiscovery,
            requestAdapterOccupancy: requestAdapterOccupancy,
            releaseAdapterOccupancy: releaseAdapterOccupancy
        )
    }

    /// DB・CloudKit・OBD が利用不能なフォールバック構成の `PIDExplorerModel` を生成します。
    ///
    /// 責務: テスト互換や未初期化ルートモデル向けに、全永続化・遠隔境界が明示的利用不能となる安全なモデルを返します。
    /// - Returns: 利用不能境界ベースの `PIDExplorerModel`。
    static func makeFallbackModel() -> PIDExplorerModel {
        let customRepo = UnavailableCustomOBDPIDDefinitionRepository()
        let snapshotRepo = UnavailablePIDDiscoverySnapshotRepository()
        let cacheRepo = UnavailableCommunityPIDCacheRepository()
        let remotePort = UnavailableCommunityPIDSubmissionRemotePort()
        let sessionRepo = UnavailableConnectionSessionRepository()
        let samplingPort = OBDLinkEXPIDTelemetryAdapter { _ in throw VehicleIdentificationError.transportUnsupported }
        let fingerprintProvider: @Sendable (String) -> String = { CommunityPIDReporterFingerprint.value(for: $0) }
        return PIDExplorerModel(
            liveDiscovery: RunPIDLiveDiscoveryUseCase(samplingPort: samplingPort, snapshotRepository: snapshotRepo),
            manageCustomPID: ManageCustomOBDPIDUseCase(repository: customRepo),
            submitCommunityPID: SubmitCommunityPIDUseCase(
                customPIDRepository: customRepo,
                cacheRepository: cacheRepo,
                reporterFingerprint: fingerprintProvider,
                sha256Hex: sha256Hex
            ),
            submitReliabilityReport: SubmitPIDReliabilityReportUseCase(
                cacheRepository: cacheRepo,
                reporterFingerprint: fingerprintProvider,
                sha256Hex: sha256Hex
            ),
            synchronizeCommunityPID: SynchronizeCommunityPIDUseCase(
                remotePort: remotePort,
                cacheRepository: cacheRepo,
                customPIDRepository: customRepo,
                sha256Hex: sha256Hex
            ),
            sessionHexPort: ExtractExperimentalRawHexUseCase(
                sessionRepository: sessionRepo,
                rawLogRepository: sessionRepo,
                definitionRepository: UnavailableOBDPIDDefinitionRepository(),
                customDefinitionRepository: customRepo,
                vehicleRepository: UnavailableVehicleRepository()
            ),
            canStartDiscovery: { false }
        )
    }

    /// `ApplicationRootModels` 構築前に `PIDExplorerModel` を生成し、`LiveTelemetry`・`VehicleManagement` との双方向排他および削除ドレイン接続処理を返します。
    ///
    /// 責務: 単一の実 `PIDExplorerModel` インスタンスを `ApplicationRootModels(..., pidExplorer:)` へ直接注入できるよう先に生成・排他配線し、
    /// `Unavailable*` フォールバックモデルの残留を防ぎます。
    /// - Returns: 排他配線済みの実 `PIDExplorerModel` と、構築済み `ApplicationRootModels` へ削除ドレインを接続するクロージャの組。
    static func makeRootExplorer(
        liveTelemetry: LiveTelemetryModel,
        vehicleManagement: VehicleManagementModel,
        database: ApplicationDatabaseConnection,
        sessionStorage: any ConnectionSessionRepository & ConnectionSessionRawLogRepository,
        definitionRepository: any OBDPIDDefinitionRepository,
        vehicleRepository: any VehicleRepository,
        localeProvider: @escaping @Sendable () -> Locale,
        makeTransport: (@MainActor @Sendable (OBDConnectionEndpoint) throws -> any OBDCommandTransport)? = nil,
        additionalCanStartDiscovery: @escaping @MainActor () -> Bool = { true }
    ) -> (model: PIDExplorerModel, connectAccountDeletionDrain: @MainActor (ApplicationRootModels) -> Void) {
        let outboxDrain = PIDExplorerOutboxDrainController()
        let transportFactory = makeTransport ?? defaultPlatformTransportFactory
        let pidExplorer = makeModel(
            database: database,
            sessionStorage: sessionStorage,
            definitionRepository: definitionRepository,
            vehicleRepository: vehicleRepository,
            makeTransport: transportFactory,
            localeProvider: localeProvider,
            canStartDiscovery: { [weak liveTelemetry] in
                !(liveTelemetry?.state.isConnectionActive ?? false) && additionalCanStartDiscovery()
            },
            requestAdapterOccupancy: { [weak vehicleManagement] generation in
                vehicleManagement?.acquirePIDDiscoveryOccupancy(generation: generation) ?? false
            },
            releaseAdapterOccupancy: { [weak vehicleManagement] generation in
                vehicleManagement?.releasePIDDiscoveryOccupancy(generation: generation)
            },
            outboxDrainController: outboxDrain
        )
        vehicleManagement.isPIDDiscoveryActive = { [weak pidExplorer] in
            pidExplorer?.isPIDDiscoveryActive ?? false
        }
        vehicleManagement.cancelPIDDiscoveryAndWait = { [weak pidExplorer] in
            await pidExplorer?.stopDiscoveryAndWait()
        }
        let connectAccountDeletionDrain: @MainActor (ApplicationRootModels) -> Void = { models in
            models.connectAccountDeletionDrain(
                suspendCommunityPIDOutbox: { outboxDrain.beginSuspension() },
                stopPIDDiscovery: {
                    pidExplorer.send(.accountIdentifierChanged(nil))
                    await pidExplorer.stopDiscoveryAndWait()
                },
                cancelCommunityPIDOutbox: { await outboxDrain.suspendAndDrain() },
                resumeCommunityPIDOutbox: { outboxDrain.resume() }
            )
        }
        return (model: pidExplorer, connectAccountDeletionDrain: connectAccountDeletionDrain)
    }

    /// ライブ PID 探索が進行中であれば停止・通信ドレイン完了を待ってから後続処理を実行します。
    ///
    /// 責務: `LiveTelemetry` 開始経路から `.pidDiscovery` 占有を安全に引き剥がします（非探索時は同期実行）。
    static func performAfterDrainingDiscovery(
        _ pidExplorer: @escaping @MainActor () -> PIDExplorerModel?,
        action: @escaping @MainActor () -> Void
    ) {
        if let explorer = pidExplorer(), explorer.isPIDDiscoveryActive {
            Task { @MainActor in
                await explorer.stopDiscoveryAndWait()
                action()
            }
        } else {
            action()
        }
    }

    /// プラットフォーム既定の OBD Transport 生成クロージャを返します。
    private static var defaultPlatformTransportFactory: @MainActor @Sendable (OBDConnectionEndpoint) throws -> any OBDCommandTransport {
        #if os(macOS)
        return { endpoint in
            try MacOSApplicationComposition.makeOBDCommandTransport(for: endpoint)
        }
        #elseif os(iOS)
        let externalAccessoryConfiguration = IOSExternalAccessoryProtocolConfiguration()
        let residentLink = IOSApplicationComposition.residentLink
        return { endpoint in
            try IOSApplicationComposition.makeBluetoothOBDTransport(
                for: endpoint,
                configuration: externalAccessoryConfiguration,
                residentLink: residentLink,
                isTelemetry: true
            )
        }
        #endif
    }
}

/// アカウント削除時に進行中のコミュニティPID送信・同期タスクを停止・完了待機するための制御コントローラです。
final class PIDExplorerOutboxDrainController: @unchecked Sendable {
    private let lock = NSLock()
    private var isSuspended = false
    private var activeCancellations: [UUID: @Sendable () -> Void] = [:]
    private var idleContinuations: [CheckedContinuation<Void, Never>] = []

    /// 空の待機状態でドレインコントローラを生成します。
    ///
    /// 責務: インフライトのコミュニティ送信・同期タスク追跡状態を初期化します。
    init() {}

    /// 公開DBポートをこのコントローラの停止・ドレイン監視下に包んだプロキシを返します。
    ///
    /// 責務: すべての送信・取得呼び出しをアカウント削除時の強制キャンセル対象として登録します。
    fileprivate func wrapping(_ base: any CommunityPIDSubmissionRemotePort) -> any CommunityPIDSubmissionRemotePort {
        OutboxDrainRemotePortProxy(base: base, controller: self)
    }

    /// 新規リモート通信の受付を即座に拒否し、進行中タスクすべてにキャンセルを発行します。
    ///
    /// 責務: `suspendAutomaticUpload` から同期呼び出しされ、以降の送信開始を遮断します。
    func beginSuspension() {
        let cancellations: [@Sendable () -> Void] = lock.withLock {
            isSuspended = true
            return Array(activeCancellations.values)
        }
        cancellations.forEach { $0() }
    }

    /// 進行中タスクをすべてキャンセルし、実行中が 0 件になるまで非同期待機します。
    ///
    /// 責務: GRDB アウトボックス・キャッシュテーブル消去前に進行中ネットワーク処理を完全に停止させます。
    func suspendAndDrain() async {
        beginSuspension()
        let isAlreadyIdle = lock.withLock { activeCancellations.isEmpty }
        guard !isAlreadyIdle else { return }
        await withCheckedContinuation { continuation in
            let shouldResumeImmediately = lock.withLock {
                if activeCancellations.isEmpty {
                    return true
                }
                idleContinuations.append(continuation)
                return false
            }
            if shouldResumeImmediately {
                continuation.resume()
            }
        }
    }

    /// 停止状態を解除し、削除失敗復帰後にアウトボックス送信を再開可能にします。
    ///
    /// 責務: 探索自体は再開せず、コミュニティアウトボックス同期の許可状態のみを復元します。
    func resume() {
        lock.withLock {
            isSuspended = false
        }
    }

    /// インフライト管理下でリモート操作を実行し、停止指示時は即座にキャンセルを伝播します。
    ///
    /// 責務: タスク登録と完了通知の対称性を保ち、ドレイン待機漏れを防ぎます。
    fileprivate func run<T: Sendable>(_ operation: @Sendable @escaping () async throws -> T) async throws -> T {
        let taskID = UUID()
        let reserved = lock.withLock { () -> Bool in
            guard !isSuspended, !Task.isCancelled else { return false }
            activeCancellations[taskID] = {}
            return true
        }
        guard reserved else { throw CancellationError() }

        let innerTask = Task { try await operation() }
        let shouldCancelImmediately = lock.withLock { () -> Bool in
            activeCancellations[taskID] = { innerTask.cancel() }
            return isSuspended || Task.isCancelled
        }
        if shouldCancelImmediately { innerTask.cancel() }

        defer {
            let pendingIdle: [CheckedContinuation<Void, Never>] = lock.withLock {
                activeCancellations.removeValue(forKey: taskID)
                guard activeCancellations.isEmpty else { return [] }
                let drained = idleContinuations
                idleContinuations.removeAll()
                return drained
            }
            pendingIdle.forEach { $0.resume() }
        }
        return try await withTaskCancellationHandler {
            try await innerTask.value
        } onCancel: {
            innerTask.cancel()
        }
    }
}

/// `PIDExplorerOutboxDrainController` を通じて全メソッドを直列・キャンセル監視するリモートポートプロキシです。
private struct OutboxDrainRemotePortProxy: CommunityPIDSubmissionRemotePort {
    let base: any CommunityPIDSubmissionRemotePort
    let controller: PIDExplorerOutboxDrainController

    /// 投稿送信をドレイン監視下で転送します。
    ///
    /// 責務: 削除停止時はキャンセルを返し、通常時は基底ストアへ委譲します。
    func submitDefinition(_ submission: CommunityPIDSubmission) async throws -> CommunityPIDSubmission {
        try await controller.run { try await base.submitDefinition(submission) }
    }

    /// 投稿取得をドレイン監視下で転送します。
    ///
    /// 責務: 削除停止時はキャンセルを返し、通常時は基底ストアへ委譲します。
    func fetchSubmission(recordName: String) async throws -> CommunityPIDSubmission? {
        try await controller.run { try await base.fetchSubmission(recordName: recordName) }
    }

    /// 型式別投稿一覧取得をドレイン監視下で転送します。
    ///
    /// 責務: 削除停止時はキャンセルを返し、通常時は基底ストアへ委譲します。
    func fetchSubmissions(vehicleModelCode: String) async throws -> [CommunityPIDSubmission] {
        try await controller.run { try await base.fetchSubmissions(vehicleModelCode: vehicleModelCode) }
    }

    /// 信頼性報告送信をドレイン監視下で転送します。
    ///
    /// 責務: 削除停止時はキャンセルを返し、通常時は基底ストアへ委譲します。
    func submitReliabilityReport(_ report: CommunityPIDReliabilityReport) async throws {
        try await controller.run { try await base.submitReliabilityReport(report) }
    }

    /// 信頼性報告単一取得をドレイン監視下で転送します。
    ///
    /// 責務: 削除停止時はキャンセルを返し、通常時は基底ストアへ委譲します。
    func fetchReliabilityReport(recordName: String) async throws -> CommunityPIDReliabilityReport? {
        try await controller.run { try await base.fetchReliabilityReport(recordName: recordName) }
    }

    /// 信頼性報告一覧取得をドレイン監視下で転送します。
    ///
    /// 責務: 削除停止時はキャンセルを返し、通常時は基底ストアへ委譲します。
    func fetchReliabilityReports(
        definitionKey: String,
        reportedFormulaDigest: String,
        since earliestDate: Date,
        until latestDate: Date,
        limit: Int
    ) async throws -> [CommunityPIDReliabilityReport] {
        try await controller.run {
            try await base.fetchReliabilityReports(
                definitionKey: definitionKey,
                reportedFormulaDigest: reportedFormulaDigest,
                since: earliestDate,
                until: latestDate,
                limit: limit
            )
        }
    }
}
