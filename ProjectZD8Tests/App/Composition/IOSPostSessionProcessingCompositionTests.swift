#if os(iOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `IOSPostSessionProcessingComposition` のアカウント削除ドレイン遮断、失敗復帰再開、非再予約、共有コーディネータ直列化を検証します。
@MainActor
final class IOSPostSessionProcessingCompositionTests: XCTestCase {
    /// アカウント削除ドレイン開始で `sessionEndPersisted` が遮断され、予約取消と実行中タスクのキャンセル・完了待機が行われることを検証します。
    ///
    /// 責務: `beginAccountDeletionDrain` と `waitUntilDrainedForAccountDeletion` によるすり抜け防止と完全待機を確認します。
    func testAccountDeletionDrainBlocksSessionEndPersistedAndCancelsActiveWork() async {
        let harness = IOSCompositionTestHarness()
        harness.settingsStore.settingsByAccount["account-1"] = AccountSettings(automaticSessionUploadEnabled: true)
        var immediateStarted = false
        var activeTaskCancelled = false
        var activeTaskWaitCompleted = false

        let run = harness.makeComposition(
            cancelActiveSchedulerTask: { activeTaskCancelled = true },
            waitForActiveSchedulerTask: { activeTaskWaitCompleted = true }
        )
        let useCase = run.makeRunUseCase(
            isRecordingActive: { false },
            resolveAccountIdentifier: { "account-1" },
            upload: { _ in },
            uploadLocationTracks: { _ in
                immediateStarted = true
                try await harness.trackGate.wait()
                return ConnectionSessionLocationTrackUploadReport(uploadedSessionIDs: [], purgedSessionIDs: [])
            },
            evictStaleRawLogs: { _ in }
        )
        _ = useCase

        // 進行中の即時軌跡送信を開始させてから削除ドレインへ入る
        run.sessionEndPersisted(makeEndedSession(accountIdentifier: "account-1"))
        await LocationRecordingBoundedWaiter.waitUntil("即時軌跡送信がゲートへ到達する") {
            immediateStarted && harness.trackGate.isWaiting
        }

        run.beginAccountDeletionDrain()
        XCTAssertTrue(activeTaskCancelled)
        XCTAssertEqual(harness.scheduler.cancelScheduledCount, 1)
        XCTAssertTrue(harness.diagnostics.events.contains(.cancelledScheduled))

        // ドレイン開始後の sessionEndPersisted はすり抜けない
        let scheduleCountBefore = harness.scheduler.requiresNetworkConnectivityRequests.count
        run.sessionEndPersisted(makeEndedSession(accountIdentifier: "account-1"))
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(harness.scheduler.requiresNetworkConnectivityRequests.count, scheduleCountBefore)

        await run.waitUntilDrainedForAccountDeletion()
        XCTAssertTrue(activeTaskWaitCompleted)
        XCTAssertTrue(harness.trackGate.didObserveCancel)
        XCTAssertFalse(harness.coordinator.isActive)
        XCTAssertEqual(harness.trackSyncDiagnostics.events, [])
    }

    /// アカウント削除失敗復帰後に `resumeAfterAccountDeletion` を呼ぶと後処理予約と即時軌跡送信が再開することを検証します。
    ///
    /// 責務: 削除ドレイン後のゲート再開で `sessionEndPersisted` が再び機能することを確認します。
    func testResumeAfterAccountDeletionReenablesSchedulingAndImmediateUpload() async {
        let harness = IOSCompositionTestHarness()
        harness.settingsStore.settingsByAccount["account-1"] = AccountSettings(automaticSessionUploadEnabled: true)
        var immediateUploadAccounts: [String] = []
        let composition = harness.makeComposition()
        _ = composition.makeRunUseCase(
            isRecordingActive: { false },
            resolveAccountIdentifier: { "account-1" },
            upload: { _ in },
            uploadLocationTracks: { account in
                immediateUploadAccounts.append(account)
                return ConnectionSessionLocationTrackUploadReport(
                    uploadedSessionIDs: [ConnectionSessionID()],
                    purgedSessionIDs: []
                )
            },
            evictStaleRawLogs: { _ in }
        )

        await composition.waitUntilDrainedForAccountDeletion()
        composition.sessionEndPersisted(makeEndedSession(accountIdentifier: "account-1"))
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(harness.scheduler.requiresNetworkConnectivityRequests, [])
        XCTAssertEqual(immediateUploadAccounts, [])

        composition.resumeAfterAccountDeletion()
        composition.sessionEndPersisted(makeEndedSession(accountIdentifier: "account-1"))
        await LocationRecordingBoundedWaiter.waitUntil("再開後の即時軌跡送信が完了する") {
            immediateUploadAccounts == ["account-1"]
        }

        XCTAssertEqual(harness.scheduler.requiresNetworkConnectivityRequests, [true])
        XCTAssertEqual(harness.trackSyncDiagnostics.events, [.succeeded(uploadedCount: 1)])
    }

    /// アカウント未解決（`.deferredForUnavailableAccount`）時に `makeRunUseCase` が再予約を行わないことを検証します。
    ///
    /// 責務: サインアウト状態での `BGProcessingTask` 無限再予約停止を確認します。
    func testMakeRunUseCaseDoesNotRescheduleWhenAccountUnavailable() async {
        let harness = IOSCompositionTestHarness()
        let composition = harness.makeComposition()
        let useCase = composition.makeRunUseCase(
            isRecordingActive: { false },
            resolveAccountIdentifier: { nil },
            upload: { _ in XCTFail("アカウント未解決時はアップロードされないはずです") },
            uploadLocationTracks: { _ in
                XCTFail("アカウント未解決時は軌跡送信されないはずです")
                return ConnectionSessionLocationTrackUploadReport(uploadedSessionIDs: [], purgedSessionIDs: [])
            },
            evictStaleRawLogs: { _ in XCTFail("アカウント未解決時は整理されないはずです") }
        )

        let outcome = await useCase.execute()

        XCTAssertEqual(outcome, .deferredForUnavailableAccount)
        XCTAssertEqual(harness.scheduler.requiresNetworkConnectivityRequests, [])
        XCTAssertEqual(harness.diagnostics.schedulingEvents, [])
    }

    /// `BGProcessingTask` ステップと即時軌跡送信が同一共有コーディネータ上で排他直列化され、ドレインで停止することを検証します。
    ///
    /// 責務: `makeRunUseCase` と `locationTrackUploadTrigger` の共有コーディネータ排他および実行中ステップのドレインを確認します。
    func testMakeRunUseCaseAndImmediateTriggerSerializeThroughSharedCoordinator() async {
        let harness = IOSCompositionTestHarness()
        harness.settingsStore.settingsByAccount["account-1"] = AccountSettings(automaticSessionUploadEnabled: true)
        var events: [String] = []
        var activeCount = 0
        var maxActiveCount = 0
        let composition = harness.makeComposition()
        let useCase = composition.makeRunUseCase(
            isRecordingActive: { false },
            resolveAccountIdentifier: { "account-1" },
            upload: { _ in
                activeCount += 1
                maxActiveCount = max(maxActiveCount, activeCount)
                events.append("bg-upload-start")
                try await harness.uploadGate.wait()
                events.append("bg-upload-end")
                activeCount -= 1
            },
            uploadLocationTracks: { _ in
                activeCount += 1
                maxActiveCount = max(maxActiveCount, activeCount)
                events.append("track-upload")
                activeCount -= 1
                return ConnectionSessionLocationTrackUploadReport(uploadedSessionIDs: [], purgedSessionIDs: [])
            },
            evictStaleRawLogs: { _ in
                activeCount += 1
                maxActiveCount = max(maxActiveCount, activeCount)
                events.append("evict")
                activeCount -= 1
            }
        )

        let bgTask = Task { @MainActor in
            await useCase.execute()
        }
        await LocationRecordingBoundedWaiter.waitUntil("BGTask の upload ステップが始まる") {
            harness.uploadGate.isWaiting
        }

        // 先行 BGTask ステップが共有コーディネータ保持中に即時軌跡送信を呼んでも割り込まず待機列に入る
        composition.sessionEndPersisted(makeEndedSession(accountIdentifier: "account-1"))
        await LocationRecordingBoundedWaiter.waitUntil("即時軌跡送信が共有コーディネータで待機する") {
            harness.coordinator.pendingWaiterCount == 1
        }
        XCTAssertEqual(events, ["bg-upload-start"])

        harness.uploadGate.release()
        let outcome = await bgTask.value
        await composition.locationTrackUploadTrigger.waitUntilIdle()

        XCTAssertEqual(outcome, .completed)
        XCTAssertEqual(maxActiveCount, 1)
        XCTAssertEqual(events, ["bg-upload-start", "bg-upload-end", "track-upload", "track-upload", "evict"])
        XCTAssertFalse(harness.coordinator.isActive)
    }

    /// 終了日時と終了理由を持つテスト用セッションを生成します。
    ///
    /// 責務: `sessionEndPersisted` へ渡せる終了済みセッションを作成します。
    private func makeEndedSession(accountIdentifier: String) -> ConnectionSession {
        var session = ConnectionSession(accountIdentifier: accountIdentifier)
        session.endedAt = Date()
        session.endReason = .userDisconnected
        return session
    }
}

/// `IOSPostSessionProcessingComposition` テスト用の境界ダブル群です。
@MainActor
private final class IOSCompositionTestHarness {
    /// 予約スパイです。
    let scheduler = PostSessionProcessingSchedulerSpy()
    /// 後処理診断スパイです。
    let diagnostics = PostSessionProcessingDiagnosticsSpy()
    /// アカウント設定ストア Fake です。
    let settingsStore = CompositionAccountSettingsStoreFake()
    /// 即時軌跡送信診断スパイです。
    let trackSyncDiagnostics = ConnectionSessionLocationTrackSyncDiagnosticsSpy()
    /// 共有の排他コーディネータです。
    let coordinator = LogHistoryCloudSynchronizationCoordinator()
    /// 即時軌跡送信の停止ゲートです。
    let trackGate = CompositionPauseGate()
    /// BGTask upload ステップの停止ゲートです。
    let uploadGate = CompositionPauseGate()

    /// 注入点を受け取ってテスト対象の `IOSPostSessionProcessingComposition` を作ります。
    ///
    /// 責務: OS 依存のないテスト用ダブルへ繋いだ `IOSPostSessionProcessingComposition` を返します。
    func makeComposition(
        cancelActiveSchedulerTask: @escaping @MainActor () -> Void = {},
        waitForActiveSchedulerTask: @escaping @MainActor () async -> Void = {}
    ) -> IOSPostSessionProcessingComposition {
        IOSPostSessionProcessingComposition(
            scheduler: scheduler,
            diagnostics: diagnostics,
            accountSettingsStore: settingsStore,
            locationTrackSyncDiagnostics: trackSyncDiagnostics,
            synchronizationCoordinator: coordinator,
            cancelActiveSchedulerTask: cancelActiveSchedulerTask,
            waitForActiveSchedulerTask: waitForActiveSchedulerTask
        )
    }
}

/// アカウント別設定をメモリ上に保持するテストストアです。
@MainActor
private final class CompositionAccountSettingsStoreFake: AccountSettingsStorePort {
    /// アカウント別の保存済み設定です。
    var settingsByAccount: [String: AccountSettings] = [:]

    /// 指定アカウントの設定を返します。
    ///
    /// 責務: メモリ辞書から設定を読み出します。
    func load(for accountIdentifier: String) -> AccountSettings? {
        settingsByAccount[accountIdentifier]
    }

    /// 指定アカウントの設定を保存します。
    ///
    /// 責務: メモリ辞書へ設定を書き込みます。
    func save(_ settings: AccountSettings, for accountIdentifier: String) {
        settingsByAccount[accountIdentifier] = settings
    }

    /// テスト対象外の監視開始を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func startObserving(for _: String, receive _: @escaping (AccountSettings) -> Void) {}

    /// テスト対象外の監視終了を無操作で受理します。
    ///
    /// 責務: プロトコル準拠のための空実装です。
    func stopObserving() {}
}

/// キャンセル検知付きの待機制御ゲートです。
@MainActor
private final class CompositionPauseGate {
    /// 待機中の継続です。
    private var continuation: CheckedContinuation<Void, any Error>?
    /// キャンセルが発生したかどうかです。
    private(set) var didObserveCancel = false

    /// ゲートで待機中かどうかです。
    var isWaiting: Bool { continuation != nil }

    /// 解放またはキャンセルまで待機します。
    ///
    /// 責務: 非同期ステップをテスト制御可能な状態で一時停止させます。
    func wait() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enqueue(continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancel()
            }
        }
    }

    /// 待機継続を登録します。既にキャンセル済みなら即時終了します。
    ///
    /// 責務: 登録とキャンセル検査を同期的に実行します。
    private func enqueue(_ continuation: CheckedContinuation<Void, any Error>) {
        if Task.isCancelled {
            didObserveCancel = true
            continuation.resume(throwing: CancellationError())
            return
        }
        self.continuation = continuation
    }

    /// 待機中の継続をキャンセルで再開します。
    ///
    /// 責務: `@MainActor` 上で安全に 1 回だけ継続を再開します。
    private func cancel() {
        didObserveCancel = true
        continuation?.resume(throwing: CancellationError())
        continuation = nil
    }

    /// 待機中の継続を正常完了させます。
    ///
    /// 責務: 一時停止していたステップを再開します。
    func release() {
        continuation?.resume(returning: ())
        continuation = nil
    }
}
#endif
