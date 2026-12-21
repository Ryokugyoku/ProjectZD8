import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionLocationRecordingUseCase` のストリーム自発終了後の再評価、バックオフ再購読、上限停止、外部リセット、停止時取消を検証します。
@MainActor
final class SessionLocationRecordingUseCaseAutoRestartTests: XCTestCase {
    /// 後始末対象のユースケースです。
    private var activeUseCase: SessionLocationRecordingUseCase?
    /// 後始末対象の購読口です。
    private var activeSubscription: LocationUpdateSubscriptionFake?
    /// 後始末対象のスリーププローブです。
    private var activeSleepProbe: RestartSleepProbe?

    /// テスト終了時に購読・待機タスクを確実に停止します。
    ///
    /// 責務: 進行中の購読・再試行タスクと待機プローブを残さず片付けます。
    override func tearDown() async throws {
        activeUseCase?.activeSessionDidChange(nil)
        activeSubscription?.finishAll()
        activeSleepProbe?.releaseAll()
        activeUseCase = nil
        activeSubscription = nil
        activeSleepProbe = nil
        try await super.tearDown()
    }

    /// 取得中のストリーム自発終了後に遅延付き再購読が行われ、`initialAvailability = false` により `.fix` 受信まで `.recording` を誤記しないことを検証します。
    ///
    /// 責務: 自発終了 → `.locationUnavailable` 記録 → バックオフ → `initialAvailability == false` 再購読 → `.fix` で `.recording` 復帰を確認します。
    func testSelfTerminationReevaluatesWithBackoffAndInitialAvailabilityFalse() async throws {
        let context = makeContext(isRecordingEnabled: true, level: .always, isForeground: true)
        let sessionID = ConnectionSessionID()
        context.useCase.activeSessionDidChange(sessionID)

        await waitUntil("初回購読開始") { context.subscription.subscribeCallCount == 1 }
        try await yieldFix(index: 1, context: context, sessionID: sessionID)
        XCTAssertEqual(context.repository.storedEventKinds(for: sessionID), [.recording])

        context.subscription.finish()
        await waitUntil("自発終了で locationUnavailable と 1s 待機が記録される") {
            context.repository.storedEventKinds(for: sessionID) == [.recording, .locationUnavailable]
                && context.sleepProbe.recordedDelays == [.seconds(1)]
                && context.sleepProbe.isWaiting
        }

        context.sleepProbe.resumeNext()
        await waitUntil("再購読が開始される") { context.subscription.subscribeCallCount == 2 }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(
            context.repository.storedEventKinds(for: sessionID),
            [.recording, .locationUnavailable],
            "initialAvailability = false の再購読開始直後に .recording を誤記してはいけません"
        )

        try await yieldFix(index: 2, context: context, sessionID: sessionID)
        await waitUntil("位置受信で recording 事象が書かれる") {
            context.repository.storedEventKinds(for: sessionID) == [.recording, .locationUnavailable, .recording]
        }
    }

    /// `.unavailable` 受信後の自発終了や連続空終了でも、1s/2s/5s バックオフ後に上限 3 回で停止し CPU スピンしないことを検証します。
    ///
    /// 責務: 既定のバックオフ配列 `[1s, 2s, 5s]`・上限 3 回停止・空終了ループでの `.recording` 非誤記を確認します。
    func testUnavailableBeforeFinishStillRestartsAndStopsAfterThreeAttempts() async {
        let context = makeContext(isRecordingEnabled: true, level: .always, isForeground: true)
        let sessionID = ConnectionSessionID()
        context.useCase.activeSessionDidChange(sessionID)
        await waitUntil("初回購読開始") { context.subscription.subscribeCallCount == 1 }

        context.subscription.yield(.unavailable(.temporarilyUnavailable))
        await waitUntil("locationUnavailable が書かれる") {
            context.repository.storedEventKinds(for: sessionID) == [.recording, .locationUnavailable]
        }

        // 1回目〜3回目の連続自発終了（すべて空終了）
        context.subscription.finish()
        await waitUntil("1回目待機(1s)") { context.sleepProbe.recordedDelays == [.seconds(1)] && context.sleepProbe.isWaiting }
        context.sleepProbe.resumeNext()
        await waitUntil("購読2回目") { context.subscription.subscribeCallCount == 2 }

        context.subscription.finish()
        await waitUntil("2回目待機(2s)") {
            context.sleepProbe.recordedDelays == [.seconds(1), .seconds(2)] && context.sleepProbe.isWaiting
        }
        context.sleepProbe.resumeNext()
        await waitUntil("購読3回目") { context.subscription.subscribeCallCount == 3 }

        context.subscription.finish()
        await waitUntil("3回目待機(5s)") {
            context.sleepProbe.recordedDelays == [.seconds(1), .seconds(2), .seconds(5)] && context.sleepProbe.isWaiting
        }
        context.sleepProbe.resumeNext()
        await waitUntil("購読4回目") { context.subscription.subscribeCallCount == 4 }

        // 4回目の購読も空終了すると上限 3 回に到達して停止する
        context.subscription.finish()
        await waitUntil("4回目終了が観測される") { context.subscription.terminationCount == 4 }
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(context.subscription.subscribeCallCount, 4)
        XCTAssertEqual(context.sleepProbe.recordedDelays, [.seconds(1), .seconds(2), .seconds(5)])
        XCTAssertEqual(context.repository.storedEventKinds(for: sessionID), [.recording, .locationUnavailable])
    }

    /// 連続再試行上限に達した後に前面復帰や許可・設定変更が起きると、回数がリセットされて再開することを検証します。
    ///
    /// 責務: 上限到達後の外部イベント（前面復帰・設定変化）による再取得再開を確認します。
    func testExternalEventsResetConsecutiveRestartCountAfterExhaustion() async {
        let context = makeContext(isRecordingEnabled: true, level: .always, isForeground: false)
        context.sleepProbe.autoResumes = true
        let sessionID = ConnectionSessionID()
        context.useCase.activeSessionDidChange(sessionID)

        for count in 1...4 {
            await waitUntil("購読 \(count) 回目") { context.subscription.subscribeCallCount == count }
            context.subscription.finish()
        }
        await waitUntil("上限 3 回で停止する") {
            context.subscription.terminationCount == 4 && context.sleepProbe.recordedDelays.count == 3
        }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(context.subscription.subscribeCallCount, 4)

        // 前面復帰でリセットされて 5 回目の購読が始まる
        context.useCase.foregroundDidChange(isForeground: true)
        await waitUntil("前面復帰で再購読が再開する") { context.subscription.subscribeCallCount == 5 }

        // 再度設定オフ→オンでリセットが働くことも確認
        context.useCase.recordingPreferenceDidChange(isEnabled: false)
        await waitUntil("設定オフで停止") { context.subscription.terminationCount == 5 }
        context.useCase.recordingPreferenceDidChange(isEnabled: true)
        await waitUntil("設定オンで再購読") { context.subscription.subscribeCallCount == 6 }
    }

    /// `.always` 許可下での背面移行や重複通知が進行中のバックオフ待機を阻害しないことを検証します。
    ///
    /// 責務: `foregroundDidChange(false)` や同一状態の重複通知で `restartTask` がキャンセルされないことを確認します。
    func testBackgroundTransitionAndDuplicateEventsDoNotCancelPendingBackoff() async throws {
        let context = makeContext(isRecordingEnabled: true, level: .always, isForeground: true)
        let sessionID = ConnectionSessionID()
        context.useCase.activeSessionDidChange(sessionID)
        await waitUntil("初回購読開始") { context.subscription.subscribeCallCount == 1 }

        context.subscription.finish()
        await waitUntil("1s バックオフ待機に入る") { context.sleepProbe.isWaiting }

        // .always のまま背面移行 + 各重複通知
        context.useCase.foregroundDidChange(isForeground: false)
        context.useCase.foregroundDidChange(isForeground: false)
        context.useCase.permissionDidChange(SessionLocationRecordingUseCaseHarness.permission(.always))
        context.useCase.recordingPreferenceDidChange(isEnabled: true)
        context.useCase.activeSessionDidChange(sessionID)
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(context.sleepProbe.cancelledCount, 0)
        XCTAssertTrue(context.sleepProbe.isWaiting)

        context.sleepProbe.resumeNext()
        await waitUntil("バックオフ完了後に予定通り再購読する") { context.subscription.subscribeCallCount == 2 }
        try await yieldFix(index: 1, context: context, sessionID: sessionID)
        await waitUntil("位置受信で recording に戻る") {
            context.repository.storedEventKinds(for: sessionID) == [.recording, .locationUnavailable, .recording]
        }
    }

    /// バックオフ待機中に `stopAcquiring`（`.whenInUse` の背面移行やセッション終了）が起きると `restartTask` がキャンセルされることを検証します。
    ///
    /// 責務: `recordingTask == nil` のバックオフ待機中でも `stopAcquiring()` が待機タスクを取り消すことを確認します。
    func testStopAcquiringCancelsPendingRestartTaskWhileRecordingTaskIsNil() async {
        let context = makeContext(isRecordingEnabled: true, level: .whenInUse, isForeground: true)
        let sessionID = ConnectionSessionID()
        context.useCase.activeSessionDidChange(sessionID)
        await waitUntil("初回購読開始") { context.subscription.subscribeCallCount == 1 }

        context.subscription.finish()
        await waitUntil("バックオフ待機に入る") { context.sleepProbe.isWaiting }

        context.useCase.foregroundDidChange(isForeground: false)
        await waitUntil("背面移行で待機中の再試行がキャンセルされる") { context.sleepProbe.cancelledCount == 1 }
        await LocationRecordingBoundedWaiter.settle()

        XCTAssertEqual(context.subscription.subscribeCallCount, 1)
        XCTAssertEqual(
            context.repository.storedEventKinds(for: sessionID),
            [.recording, .locationUnavailable, .backgroundWithoutAlwaysAuthorization]
        )

        // 別ケース: 前面復帰して再度バックオフに入り、activeSessionDidChange(nil) でもキャンセルされる
        context.useCase.foregroundDidChange(isForeground: true)
        await waitUntil("前面復帰で購読2回目") { context.subscription.subscribeCallCount == 2 }
        context.subscription.finish()
        await waitUntil("2回目のバックオフ待機に入る") { context.sleepProbe.isWaiting }

        context.useCase.activeSessionDidChange(nil)
        await waitUntil("セッション終了で待機中の再試行がキャンセルされる") { context.sleepProbe.cancelledCount == 2 }
    }

    /// `sleep` が非キャンセルエラーで中断した場合でも `restartTask` が解放され、次の機会に再開できることを検証します。
    ///
    /// 責務: `clearRestartTaskIfCurrent` によりエラー後に再試行状態が固着しないことを確認します。
    func testNonCancellationSleepErrorClearsRestartTask() async {
        let context = makeContext(isRecordingEnabled: true, level: .always, isForeground: true)
        context.sleepProbe.errorToThrow = NSError(domain: "SleepProbeTest", code: 7)
        let sessionID = ConnectionSessionID()
        context.useCase.activeSessionDidChange(sessionID)
        await waitUntil("初回購読開始") { context.subscription.subscribeCallCount == 1 }

        context.subscription.finish()
        await waitUntil("sleep エラーが観測される") { context.sleepProbe.recordedDelays == [.seconds(1)] }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(context.subscription.subscribeCallCount, 1)

        context.sleepProbe.errorToThrow = nil
        context.sleepProbe.autoResumes = true
        context.useCase.permissionDidChange(SessionLocationRecordingUseCaseHarness.permission(.whenInUse))
        await waitUntil("外部変化で再購読が再開できる") { context.subscription.subscribeCallCount == 2 }
    }

    /// 別セッションへの切替で進行中バックオフが取り消されて新セッションが即開始し、上限到達後の `permissionDidChange` 単体でも再開することを検証します。
    ///
    /// 責務: 非 `nil` セッション切替時のキャンセル・リセットおよび許可状態変化単体での回数リセットを確認します。
    func testNonNilSessionSwitchAndPermissionChangeResetPendingBackoff() async {
        let context = makeContext(isRecordingEnabled: true, level: .always, isForeground: true)
        let firstSession = ConnectionSessionID()
        let secondSession = ConnectionSessionID()
        context.useCase.activeSessionDidChange(firstSession)
        await waitUntil("初回購読開始") { context.subscription.subscribeCallCount == 1 }

        context.subscription.finish()
        await waitUntil("1s バックオフ待機に入る") { context.sleepProbe.isWaiting }

        // 別セッション ID へ切り替えると待機中バックオフを取消し、新セッションで即購読開始
        context.useCase.activeSessionDidChange(secondSession)
        await waitUntil("旧バックオフ取消と新セッション購読開始") {
            context.sleepProbe.cancelledCount == 1 && context.subscription.subscribeCallCount == 2
        }

        // 上限 3 回到達で停止させた後、permissionDidChange(.whenInUse) 単体で再開する
        context.sleepProbe.autoResumes = true
        for count in 2...5 {
            await waitUntil("購読 \(count) 回目") { context.subscription.subscribeCallCount == count }
            context.subscription.finish()
        }
        await waitUntil("上限到達で停止する") { context.subscription.terminationCount == 5 }
        await LocationRecordingBoundedWaiter.settle()
        XCTAssertEqual(context.subscription.subscribeCallCount, 5)

        context.useCase.permissionDidChange(SessionLocationRecordingUseCaseHarness.permission(.whenInUse))
        await waitUntil("許可変化単体で再購読が再開する") { context.subscription.subscribeCallCount == 6 }
    }

    /// 決定論的 `sleep` 注入付きのテスト対象一式を生成します。
    ///
    /// 責務: 購読口・保存先・診断・スリーププローブを結び付けたユースケースを構築します。
    private func makeContext(
        isRecordingEnabled: Bool,
        level: LocationAuthorizationLevel,
        isForeground: Bool
    ) -> (
        useCase: SessionLocationRecordingUseCase,
        subscription: LocationUpdateSubscriptionFake,
        repository: ConnectionSessionLocationRepositorySpy,
        sleepProbe: RestartSleepProbe
    ) {
        let subscription = LocationUpdateSubscriptionFake()
        let repository = ConnectionSessionLocationRepositorySpy()
        let diagnostics = SessionLocationRecordingDiagnosticsSpy()
        let sleepProbe = RestartSleepProbe()
        let useCase = SessionLocationRecordingUseCase(
            locations: subscription,
            recorder: ConnectionSessionLocationRecorder(repository: repository, diagnostics: diagnostics),
            repository: repository,
            diagnostics: diagnostics,
            isRecordingEnabled: isRecordingEnabled,
            permission: SessionLocationRecordingUseCaseHarness.permission(level),
            isForeground: isForeground,
            now: { SessionLocationRecordingUseCaseHarness.fixedNow },
            sleep: { try await sleepProbe.sleep($0) }
        )
        activeUseCase = useCase
        activeSubscription = subscription
        activeSleepProbe = sleepProbe
        return (useCase, subscription, repository, sleepProbe)
    }

    /// 指定セッションへ位置を 1 件流して保存されるまで待ちます。
    ///
    /// 責務: テスト入力の位置が保存役を通して記録されるまで期限付きで待機します。
    private func yieldFix(
        index: Int,
        context: (
            useCase: SessionLocationRecordingUseCase,
            subscription: LocationUpdateSubscriptionFake,
            repository: ConnectionSessionLocationRepositorySpy,
            sleepProbe: RestartSleepProbe
        ),
        sessionID: ConnectionSessionID
    ) async throws {
        let fix = try ConnectionSessionLocationTestValues.fix(index: index)
        context.subscription.yield(.fix(fix))
        await waitUntil("位置 \(index) が保存される") {
            context.repository.storedFixes(for: sessionID).last == fix
        }
    }

    /// 期限付き待機を簡潔に呼び出します。
    ///
    /// 責務: 非同期条件が成立するまで `LocationRecordingBoundedWaiter` で待機します。
    private func waitUntil(
        _ description: String,
        file: StaticString = #filePath,
        line: UInt = #line,
        condition: () -> Bool
    ) async {
        await LocationRecordingBoundedWaiter.waitUntil(description, file: file, line: line, condition: condition)
    }
}

/// 再試行のバックオフ待機を実時間なしで記録・制御するプローブです。
@MainActor
private final class RestartSleepProbe {
    /// 待機中のエントリです。
    private struct Entry {
        /// キャンセル時の一意特定用識別子です。
        let id: UUID
        /// 再開用継続です。
        let continuation: CheckedContinuation<Void, any Error>
    }

    /// `sleep` に渡された待機時間一覧です。
    private(set) var recordedDelays: [Duration] = []
    /// 待機中にキャンセルが観測された回数です。
    private(set) var cancelledCount = 0
    /// `true` にすると待機せず即座に戻ります。
    var autoResumes = false
    /// 設定時に `sleep` が即座に投げるエラーです。
    var errorToThrow: (any Error)?
    /// 待機中の継続一覧です。
    private var entries: [Entry] = []

    /// 現在再開待ちの `sleep` があるかどうかです。
    var isWaiting: Bool { !entries.isEmpty }

    /// 指定された待機時間を記録し、設定またはテストの指示まで待機します。
    ///
    /// 責務: 実時間を消費せず、呼び出し回数・遅延値・キャンセルを観測可能にします。
    func sleep(_ duration: Duration) async throws {
        recordedDelays.append(duration)
        if let errorToThrow { throw errorToThrow }
        if autoResumes { return }

        let entryID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                enqueueEntry(id: entryID, continuation: continuation)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelEntry(id: entryID)
            }
        }
    }

    /// 待機エントリを登録します。既にキャンセル済みなら即時終了します。
    ///
    /// 責務: 登録とキャンセル検査を同期的に実行します。
    private func enqueueEntry(id: UUID, continuation: CheckedContinuation<Void, any Error>) {
        if Task.isCancelled {
            cancelledCount += 1
            continuation.resume(throwing: CancellationError())
            return
        }
        entries.append(Entry(id: id, continuation: continuation))
    }

    /// 先頭の待機中 `sleep` を正常再開させます。
    ///
    /// 責務: バックオフ 1 回分の時間経過をテストから決定的に進めます。
    func resumeNext() {
        guard !entries.isEmpty else { return }
        entries.removeFirst().continuation.resume(returning: ())
    }

    /// 残っている待機継続をすべてキャンセル解放します。
    ///
    /// 責務: テスト後始末時の continuation リークを防ぎます。
    func releaseAll() {
        let pending = entries
        entries.removeAll()
        pending.forEach { $0.continuation.resume(throwing: CancellationError()) }
    }

    /// 指定識別子の待機エントリをキャンセルで再開します。
    ///
    /// 責務: 二重 `resume` を防ぎながら該当待機だけを取り消します。
    private func cancelEntry(id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let entry = entries.remove(at: index)
        cancelledCount += 1
        entry.continuation.resume(throwing: CancellationError())
    }
}
