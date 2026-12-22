import Foundation
import GRDB
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `PrepareConnectionSessionRawLogUseCase` の排他直列化とキャンセル伝播を検証します。
@MainActor
final class PrepareConnectionSessionRawLogUseCaseSynchronizationTests: XCTestCase {
    /// 先行する同期処理と `performSynchronized`（`LogHistoryCloudSynchronizationCoordinator`）経由で直列化されることを検証します。
    ///
    /// 責務: 先行ロック解放前に `downloadTransfer` が開始されない順序保証を確認します。
    func testPerformSynchronizedSerializesDownloadBehindInFlightOperation() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = try makeRemovedSession(in: local)
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let gate = ConnectionHistoryQueuePauseBox<String, Void>()
        var events: [String] = []
        let transfer = makeVerifiedTransfer(for: session)
        let cloud = CancellationAwareTransferRepository(transfer: transfer) {
            events.append("downloadStarted")
        }
        let useCase = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            performSynchronized: { try await coordinator.perform($0) }
        )

        let blockerTask = Task { @MainActor in
            try await coordinator.perform {
                events.append("blockerEntered")
                try await gate.pause(for: "blocker")
                events.append("blockerLeaving")
            }
        }
        await waitUntil { gate.isWaiting(for: "blocker") }

        let prepareTask = Task { @MainActor in
            try await useCase.execute(session: session)
        }
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(events, ["blockerEntered"])

        gate.resume(for: "blocker", returning: ())
        try await blockerTask.value
        try await prepareTask.value

        XCTAssertEqual(events, ["blockerEntered", "blockerLeaving", "downloadStarted"])
        let restored = try XCTUnwrap(local.sessions(for: "account").first)
        XCTAssertEqual(restored.rawLogSummary.localState, .available)
    }

    /// 親タスクキャンセルが `performSynchronized` 内部の `downloadTransfer` まで伝播し、`CancellationError` で中断することを検証します。
    ///
    /// 責務: `coordinator.perform` 内の `innerTask.cancel()` が転送処理のキャンセルハンドラを発火させ、DB を変更しないことを確認します。
    func testCancellationPropagatesThroughPerformSynchronizedToDownloadOperation() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = try makeRemovedSession(in: local)
        let coordinator = LogHistoryCloudSynchronizationCoordinator()
        let downloadGate = ConnectionHistoryQueuePauseBox<ConnectionSessionID, Void>()
        let cloud = CancellationAwareTransferRepository(
            transfer: makeVerifiedTransfer(for: session),
            waitHandler: { id in
                try await downloadGate.pause(for: id)
            }
        )
        let useCase = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            performSynchronized: { try await coordinator.perform($0) }
        )

        let prepareTask = Task { @MainActor in
            try await useCase.execute(session: session)
        }
        await waitUntil { downloadGate.isWaiting(for: session.id) }

        prepareTask.cancel()

        do {
            try await prepareTask.value
            XCTFail("キャンセルされたのに完了してしまいました。")
        } catch is CancellationError {
            // 期待通りキャンセルが伝播した。
        }
        await waitUntil { cloud.didTriggerCancel }
        XCTAssertTrue(cloud.didTriggerCancel)
        let persisted = try XCTUnwrap(local.sessions(for: "account").first)
        XCTAssertEqual(persisted.rawLogSummary.localState, .removed)
    }

    /// `downloadTransfer` が転送を返した直後のキャンセル検知でローカル復元と閲覧日時更新を抑止することを検証します。
    ///
    /// 責務: `PrepareConnectionSessionRawLogUseCase` 内のダウンロード後 `Task.checkCancellation()` による復元抑止を確認します。
    func testCancellationAfterDownloadTransferPreventsRestoreAndAccessUpdate() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = try makeRemovedSession(in: local)
        let gate = ConnectionHistoryQueuePauseBox<ConnectionSessionID, Void>()
        let cloud = CancellationAwareTransferRepository(
            transfer: makeVerifiedTransfer(for: session),
            checkCancellationBeforeReturning: false,
            waitHandler: { id in
                try? await gate.pause(for: id)
            }
        )
        let useCase = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud
        )

        let prepareTask = Task { @MainActor in
            try await useCase.execute(session: session)
        }
        await waitUntil { gate.isWaiting(for: session.id) }
        prepareTask.cancel()
        gate.resume(for: session.id, returning: ())

        do {
            try await prepareTask.value
            XCTFail("downloadTransfer 後キャンセル時に完了してしまいました。")
        } catch is CancellationError {
            // 期待通りキャンセル伝播した。
        }
        let persisted = try XCTUnwrap(local.sessions(for: "account").first)
        XCTAssertEqual(persisted.rawLogSummary.localState, .removed)
        XCTAssertNil(persisted.rawLogSummary.lastAccessedAt)
    }

    /// 取得した転送データの `sessionID` または `accountIdentifier` が不一致の場合に `.integrityConflict` で失敗することを検証します。
    ///
    /// 責務: UseCase 内の整合性ガードが他セッションや他アカウントの転送復元を防ぎ、DB を変更しないことを確認します。
    func testIntegrityConflictOnMismatchedSessionIDOrAccountIdentifierDoesNotModifyDatabase() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let target = try makeRemovedSession(in: local)
        let other = try makeRemovedSession(in: local)

        let mismatchedIDCloud = CancellationAwareTransferRepository(transfer: makeVerifiedTransfer(for: other))
        let mismatchedIDUseCase = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: mismatchedIDCloud
        )
        do {
            try await mismatchedIDUseCase.execute(session: target)
            XCTFail("sessionID 不一致時に成功してしまいました。")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .integrityConflict)
        }

        let wrongAccountSession = ConnectionSession(
            id: target.id,
            accountIdentifier: "other-account",
            startedAt: target.startedAt,
            vehicle: target.vehicle
        )
        let mismatchedAccountCloud = CancellationAwareTransferRepository(
            transfer: makeVerifiedTransfer(for: wrongAccountSession)
        )
        let mismatchedAccountUseCase = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: mismatchedAccountCloud
        )
        do {
            try await mismatchedAccountUseCase.execute(session: target)
            XCTFail("accountIdentifier 不一致時に成功してしまいました。")
        } catch let error as ConnectionSessionRepositoryError {
            XCTAssertEqual(error, .integrityConflict)
        }

        let persisted = try local.sessions(for: "account").reduce(into: [:]) { $0[$1.id] = $1 }
        XCTAssertEqual(persisted[target.id]?.rawLogSummary.localState, .removed)
        XCTAssertNil(persisted[target.id]?.rawLogSummary.lastAccessedAt)
        XCTAssertEqual(persisted[other.id]?.rawLogSummary.localState, .removed)
    }

    /// 実行開始時点で既にタスクがキャンセル済みの場合は `performSynchronized` を呼ばず即座に終了します。
    ///
    /// 責務: 事前キャンセル時に不要な排他待ちや CloudKit 通信を行わないことを確認します。
    func testPreCancelledTaskThrowsWithoutEnteringPerformSynchronized() async throws {
        let local = try GRDBConnectionSessionRepository(databaseQueue: DatabaseQueue())
        let session = try makeRemovedSession(in: local)
        var performCount = 0
        let cloud = CancellationAwareTransferRepository(transfer: makeVerifiedTransfer(for: session))
        let useCase = PrepareConnectionSessionRawLogUseCase(
            sessionRepository: local,
            rawLogRepository: local,
            transferRepository: cloud,
            performSynchronized: { operation in
                performCount += 1
                try await operation()
            }
        )

        let task = Task { @MainActor in
            try await withTaskCancellationHandler {
                await Task.yield()
                try await useCase.execute(session: session)
            } onCancel: {}
        }
        task.cancel()

        do {
            try await task.value
            XCTFail("事前キャンセルされたタスクが成功してしまいました。")
        } catch is CancellationError {
            // 期待通りキャンセルされた。
        }
        XCTAssertEqual(performCount, 0)
    }

    /// ローカルから Raw 退避済みのテスト用セッションを作成します。
    ///
    /// 責務: `.removed` 状態の接続セッションをインメモリ GRDB へ登録します。
    private func makeRemovedSession(in repository: GRDBConnectionSessionRepository) throws -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: "account", startedAt: Date(timeIntervalSince1970: 100))
        session.endedAt = Date(timeIntervalSince1970: 110)
        session.endReason = .userDisconnected
        session.rawLogSummary = ConnectionSessionRawLogSummary(
            recordCount: 1,
            byteCount: 2,
            localState: .removed,
            cloudState: .uploaded,
            manifestDigest: "manifest",
            macImportReceipt: nil
        )
        try repository.importCloudMetadata(
            ConnectionSessionCloudMetadata(session: session, manifestDigest: "manifest")
        )
        return session
    }

    /// 検証済み転送データを生成します。
    ///
    /// 責務: 指定セッションに対応するテスト用 Raw エントリ付き転送 Payload を返します。
    private func makeVerifiedTransfer(for session: ConnectionSession) -> VerifiedConnectionSessionTransfer {
        let entry = ConnectionSessionRawLogEntry(
            sequence: 0,
            observedAt: Date(timeIntervalSince1970: 105),
            batchElapsedNanoseconds: 1,
            service: 0x01,
            pid: 0x0C,
            payload: [0x1A, 0xF8]
        )
        return VerifiedConnectionSessionTransfer(
            package: ConnectionSessionTransferPackage(session: session, entries: [entry]),
            manifestDigest: "manifest"
        )
    }

    /// 条件が成立するまで実行機会を譲ります。
    ///
    /// 責務: 実時間待ちなしで非同期状態の到達を待機します。
    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<2_000 where !condition() {
            await Task.yield()
        }
    }
}

/// キャンセル伝播と待機制御を同期ロックで決定的に観測できるテスト用転送リポジトリです。
@MainActor
private final class CancellationAwareTransferRepository: ConnectionSessionTransferRepository {
    /// スレッドセーフにキャンセル発火を同期記録するボックスです。
    private nonisolated final class CancelFlagBox: @unchecked Sendable {
        private let lock = NSLock()
        private var triggered = false

        /// キャンセル発火を同期的に記録します。
        func markTriggered() {
            lock.lock()
            triggered = true
            lock.unlock()
        }

        /// キャンセル発火済みかどうかを返します。
        var isTriggered: Bool {
            lock.lock()
            defer { lock.unlock() }
            return triggered
        }
    }

    /// 返却する検証済み転送です。
    private let transfer: VerifiedConnectionSessionTransfer
    /// ダウンロード開始時に呼ぶフックです。
    private let onStart: @MainActor () -> Void
    /// `transfer` 返却前にキャンセル確認を行うかどうかです。
    private let checkCancellationBeforeReturning: Bool
    /// ダウンロード完了を任意で待機する非同期フックです。
    private let waitHandler: (@MainActor (ConnectionSessionID) async throws -> Void)?
    /// 同期記録されるキャンセル観測ボックスです。
    private let cancelBox = CancelFlagBox()

    /// キャンセルハンドラが発火したかどうかを返します。
    var didTriggerCancel: Bool { cancelBox.isTriggered }

    /// 制御フックを指定して生成します。
    ///
    /// 責務: ダウンロード開始・待機・キャンセルの各時点を観測できるようにします。
    init(
        transfer: VerifiedConnectionSessionTransfer,
        onStart: @escaping @MainActor () -> Void = {},
        checkCancellationBeforeReturning: Bool = true,
        waitHandler: (@MainActor (ConnectionSessionID) async throws -> Void)? = nil
    ) {
        self.transfer = transfer
        self.onStart = onStart
        self.checkCancellationBeforeReturning = checkCancellationBeforeReturning
        self.waitHandler = waitHandler
    }

    /// このテストではアップロードを実行しません。
    ///
    /// 責務: 未使用の契約を失敗で満たします。
    func upload(_ package: ConnectionSessionTransferPackage, for accountIdentifier: String) async throws -> String {
        throw ConnectionSessionRepositoryError.invalidState
    }

    /// 固定転送一覧を返します。
    ///
    /// 責務: 全件取得契約を満たします。
    func downloadTransfers(for accountIdentifier: String) async throws -> [VerifiedConnectionSessionTransfer] {
        [transfer]
    }

    /// キャンセル伝播を観測しながら単一セッション転送を返します。
    ///
    /// 責務: `withTaskCancellationHandler` 経由で `cancelBox` への同期記録を行い、完了待機後に固定転送を返します。
    func downloadTransfer(
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws -> VerifiedConnectionSessionTransfer {
        onStart()
        let box = cancelBox
        let shouldCheck = checkCancellationBeforeReturning
        return try await withTaskCancellationHandler {
            try await waitHandler?(sessionID)
            if shouldCheck {
                try Task.checkCancellation()
            }
            return transfer
        } onCancel: {
            box.markTriggered()
        }
    }

    /// このテストでは受領証公開を行いません。
    ///
    /// 責務: 未使用の契約を空実装で満たします。
    func publishMacReceipt(
        _ receipt: ConnectionSessionMacImportReceipt,
        sessionID: ConnectionSessionID,
        for accountIdentifier: String
    ) async throws {}

    /// このテストでは空の受領証一覧を返します。
    ///
    /// 責務: 未使用の契約を空配列で満たします。
    func downloadMacReceipts(for accountIdentifier: String) async throws -> [(ConnectionSessionID, ConnectionSessionMacImportReceipt)] {
        []
    }

    /// このテストでは削除墓石を空で返します。
    ///
    /// 責務: 未使用の契約を空集合で満たします。
    func deletedSessionIDs(for accountIdentifier: String) async throws -> Set<ConnectionSessionID> {
        []
    }

    /// このテストでは削除を行いません。
    ///
    /// 責務: 未使用の契約を空実装で満たします。
    func deleteSession(_ sessionID: ConnectionSessionID, for accountIdentifier: String) async throws {}

    /// このテストでは全削除を行いません。
    ///
    /// 責務: 未使用の契約を空実装で満たします。
    func deleteAll(for accountIdentifier: String) async throws {}
}
