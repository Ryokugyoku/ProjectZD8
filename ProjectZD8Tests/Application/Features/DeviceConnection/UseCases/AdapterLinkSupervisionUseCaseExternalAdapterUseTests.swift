import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AdapterLinkSupervisionUseCase` の入力 `externalAdapterUseDidBegin()` / `externalAdapterUseDidEnd()` による
/// 監視の抑止と解除を、fake のポートを通して検証します。
@MainActor
final class AdapterLinkSupervisionUseCaseExternalAdapterUseTests: XCTestCase {
    /// 共通の fixture です。
    private typealias F = AdapterLinkSupervisionFixtures

    /// テスト中に組み立てた手段です。終了時に保留を終わらせます。
    private var harnesses: [AdapterLinkSupervisionHarness] = []

    /// 責務: 保留中の非同期呼び出しを全て終わらせます。
    override func tearDown() async throws {
        harnesses.forEach { $0.finishAllPending() }
        harnesses.removeAll()
        try await super.tearDown()
    }

    /// 責務: 手段を組み立て、終了処理の対象に加えます。
    private func makeHarness() -> AdapterLinkSupervisionHarness {
        let harness = AdapterLinkSupervisionHarness()
        harnesses.append(harness)
        return harness
    }

    /// 初期化中に手動使用が始まったら待機へ戻り、遅れて届いた初期化成功では車両確認を始めません。
    ///
    /// 責務: 取り消し後の古い初期化結果が状態を動かさず、リンクを止めないことを確認します。
    func testBeginDuringInitializationCancelsAndIgnoresLateResult() async throws {
        let harness = makeHarness()
        harness.startSignedIn()
        try await harness.makeLinkReady()

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.useCase.state, .standby)
        harness.initialization.responses.resumeOldest(with: .success(F.evidence))
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.vehicleResponse.timeouts, [])
        XCTAssertEqual(harness.link.stopCount, 0)
    }

    /// 車両確認中に手動使用が始まったら待機へ戻り、遅れて届いた「応答あり」でVINを読みに行きません。
    ///
    /// 責務: 取り消し後の古い確認結果で VIN 読取・検知通知が起きないことを確認します。
    func testBeginDuringConfirmationCancelsAndIgnoresLateResult() async throws {
        let harness = makeHarness()
        try await harness.driveToConfirming()

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.useCase.state, .standby)
        harness.vehicleResponse.responses.resumeOldest(with: .success(.responding))
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.vinReader.responses.callCount, 0)
        XCTAssertTrue(harness.notifications.presentedVehicleDetectedVINs.isEmpty)
        XCTAssertEqual(harness.link.stopCount, 0)
    }

    /// 再確認の待機中に手動使用が始まったら、待機が明けても車両確認を再開しません。
    ///
    /// 責務: 休止中の取り消し後、遅れて終わった待機で確認が始まらないことを確認します。
    func testBeginDuringPausedConfirmationIgnoresLateInterval() async throws {
        let harness = makeHarness()
        try await harness.driveToConfirming()
        try await harness.answerNoResponseAndWaitForSleep()
        let confirmations = harness.vehicleResponse.timeouts.count

        harness.useCase.externalAdapterUseDidBegin()
        harness.clock.finishOldestSleep(advancingBy: F.intervalSeconds)
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.vehicleResponse.timeouts.count, confirmations)
    }

    /// 検知済み(記録開始待ち)で手動使用が始まったら、検知通知を取り下げて待機へ戻り、[記録開始]を受け付けません。
    ///
    /// 責務: 通知の取り下げが起き、その後の記録開始選択で記録開始要求が出ないことを確認します。
    func testBeginWhileAwaitingRecordingStartDismissesNotification() async throws {
        let harness = makeHarness()
        try await harness.driveToAwaitingRecordingStart()
        let dismisses = harness.notifications.dismissCount

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.notifications.dismissCount, dismisses + 1)
        harness.useCase.recordingStartSelected()

        XCTAssertTrue(harness.recordingControl.startRequests.isEmpty)
        XCTAssertEqual(harness.link.stopCount, 0)
    }

    /// 記録中に手動使用が始まったら記録の停止を要求して終了へ進み、記録終了の通知で待機へ戻ります。
    ///
    /// 責務: 停止要求が1回出て、リンクを止めず、`recordingDidFinish(endReason:)` で待機へ戻ることを確認します。
    func testBeginWhileRecordingRequestsStopAndFinishes() async throws {
        let harness = makeHarness()
        try await harness.driveToRecording()

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.useCase.state, .finishing)
        XCTAssertEqual(harness.recordingControl.stopRequestCount, 1)
        harness.useCase.recordingDidFinish(endReason: nil)

        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.link.stopCount, 0)
    }

    /// リンク断で記録中のままのところへ手動使用が始まったら、従来どおり記録の停止を要求して終了へ進みます。
    ///
    /// 責務: リンク断では停止要求0回、手動使用の開始で停止要求1回・終了・リンクを止めないことを確認します(U2 受け入れ条件 1・10)。
    func testBeginAfterLinkLossWhileRecordingRequestsStop() async throws {
        let harness = makeHarness()
        try await harness.driveToRecording()
        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))
        XCTAssertEqual(harness.recordingControl.stopRequestCount, 0, "リンク断では止めない")

        harness.useCase.externalAdapterUseDidBegin()

        XCTAssertEqual(harness.useCase.state, .finishing)
        XCTAssertEqual(harness.recordingControl.stopRequestCount, 1)
        XCTAssertEqual(harness.link.stopCount, 0)
    }

    /// 抑止中はリンクが `ready` になっても、アプリが前面へ戻っても、初期化を始めず通知も出しません。
    ///
    /// 責務: 抑止中の再接続と前面復帰で初期化の呼び出しが起きないことを確認します。
    func testSuppressedLinkReadyAndForegroundDoNotInitialize() async throws {
        let harness = makeHarness()
        harness.startSignedIn()
        harness.useCase.externalAdapterUseDidBegin()

        harness.link.emit(.connecting)
        harness.link.emit(.ready)
        harness.useCase.appDidBecomeActive()
        try await BLEBoundedWaiter.settle()

        XCTAssertEqual(harness.initialization.responses.callCount, 0)
        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertTrue(harness.notifications.presentedVehicleDetectedVINs.isEmpty)
        XCTAssertTrue(harness.notifications.presentedRecordingStartedVINs.isEmpty)
    }

    /// 手動使用が終わったら、待機でリンクが `ready` なので、前面復帰を待たずにすぐ初期化からやり直します。
    ///
    /// 責務: 解除直後に初期化が1回呼ばれて初期化中になり、続く前面復帰で重ねて呼ばれないことを確認します(仕様1)。
    func testEndRestartsFromInitializationImmediately() async throws {
        let harness = makeHarness()
        harness.startSignedIn()
        harness.useCase.externalAdapterUseDidBegin()
        harness.link.emit(.connecting)
        harness.link.emit(.ready)
        XCTAssertEqual(harness.initialization.responses.callCount, 0)

        harness.useCase.externalAdapterUseDidEnd()
        try await harness.wait("解除直後の初期化") { harness.initialization.responses.callCount == 1 }
        XCTAssertEqual(harness.useCase.state, .initializing(linkReadyAt: harness.clock.now))

        harness.useCase.appDidBecomeActive()
        try await BLEBoundedWaiter.settle()
        XCTAssertEqual(harness.initialization.responses.callCount, 1)
    }

    /// 手動使用が終わった後の再接続(再び `ready`)で初期化からやり直します。
    ///
    /// 責務: 解除後にリンクが切れて再接続した時に初期化が1回呼ばれることを確認します。
    func testEndThenReconnectRestartsFromInitialization() async throws {
        let harness = makeHarness()
        harness.startSignedIn()
        harness.useCase.externalAdapterUseDidBegin()
        harness.link.emit(.connecting)
        harness.link.emit(.ready)
        harness.useCase.externalAdapterUseDidEnd()

        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))
        try await harness.makeLinkReady()

        XCTAssertEqual(harness.initialization.responses.callCount, 1)
    }

    /// 抑止中でもサインアウトと `stop()` はリンクを停止します。
    ///
    /// 責務: 抑止中の稼働条件の喪失が従来どおりリンク停止になることを確認します。
    func testSignOutAndStopStillStopLinkWhileSuppressed() async throws {
        let signOut = makeHarness()
        signOut.startSignedIn()
        signOut.useCase.externalAdapterUseDidBegin()
        signOut.useCase.authenticationDidChange(isSignedIn: false)
        XCTAssertEqual(signOut.link.stopCount, 1)

        let stop = makeHarness()
        stop.startSignedIn()
        stop.useCase.externalAdapterUseDidBegin()
        stop.useCase.stop()
        XCTAssertEqual(stop.link.stopCount, 1)
    }

    /// 抑止中でもリンク断は従来どおり扱われ、記録中なら停止を要求します。
    ///
    /// 責務: 抑止前の記録が手動使用開始で終了中になった後、リンク断で状態が壊れず終了中のままであることを確認します。
    func testLinkLossWhileSuppressedKeepsFinishing() async throws {
        let harness = makeHarness()
        try await harness.driveToRecording()
        harness.useCase.externalAdapterUseDidBegin()

        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))

        XCTAssertEqual(harness.useCase.state, .finishing)
        XCTAssertEqual(harness.recordingControl.stopRequestCount, 1)
    }

    /// 手動使用を一度も伝えなければ、リンクの `ready` で従来どおり初期化を始めます。
    ///
    /// 責務: 抑止の既定値が「抑止なし」であることを利用者側の入力で確認します。
    func testWithoutExternalUseLinkReadyInitializes() async throws {
        let harness = makeHarness()
        harness.startSignedIn()

        try await harness.makeLinkReady()

        XCTAssertEqual(harness.useCase.state, .initializing(linkReadyAt: harness.clock.now))
    }

    /// 非 `.ready` の常駐リンク中に手動接続が始まると一時休止し、終了後に再開されることを検証します。
    ///
    /// 責務: `suspendForExternalUse()` → `resumeFromExternalUse()` の実行と `linkPreference` 維持を確認します。
    func testBeginSuspendsNonReadyLinkAndEndResumesIt() {
        let harness = makeHarness()
        harness.startSignedIn()
        harness.link.emit(.awaitingPeripheral)

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.link.suspendCount, 1)
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)
        XCTAssertEqual(harness.useCase.currentLinkState, .idle)
        XCTAssertEqual(harness.link.stopCount, 0)

        harness.useCase.externalAdapterUseDidEnd()
        XCTAssertEqual(harness.link.resumeCount, 1)
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)
        XCTAssertEqual(harness.link.startedPreferences, [F.blePreference, F.blePreference])
    }

    /// リンクが `.ready` の時は手動接続開始でも一時休止せず、終了時も再開呼び出しを行いません。
    ///
    /// 責務: 共有利用可能な `.ready` リンクを止めない安全ガードを確認します。
    func testBeginDoesNotSuspendReadyLink() async throws {
        let harness = makeHarness()
        harness.startSignedIn()
        try await harness.makeLinkReady()

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.link.suspendCount, 0)
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)

        harness.useCase.externalAdapterUseDidEnd()
        XCTAssertEqual(harness.link.resumeCount, 0)
    }

    /// リンク断後の記録中に手動接続が割り込み、`.finishing` 中に手動接続が終了しても常駐リンクが休止再開されることを検証します。
    ///
    /// 責務: `.finishing` 中の `externalAdapterUseDidEnd()` およびその後の `recordingDidFinish(endReason:)` の二重防御を確認します。
    func testFinishingResumesSuspendedLinkWhenExternalUseEndsBeforeRecordingFinish() async throws {
        let harness = makeHarness()
        try await harness.driveToRecording()
        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.useCase.state, .finishing)
        XCTAssertEqual(harness.link.suspendCount, 1)
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)

        harness.useCase.externalAdapterUseDidEnd()
        XCTAssertEqual(harness.link.resumeCount, 1)
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)

        harness.useCase.recordingDidFinish(endReason: nil)
        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.link.resumeCount, 1)
    }

    /// `.finishing` 中に先に記録終了が届いた時は手動接続使用中につき再開せず、後続の手動接続終了で 1 回だけ再開することを検証します。
    ///
    /// 責務: `recordingDidFinish` 先着→`externalAdapterUseDidEnd` 後着の順序逆転でも永続休止せず安全に再開することを確認します。
    func testFinishingResumesSuspendedLinkWhenRecordingFinishesBeforeExternalUseEnds() async throws {
        let harness = makeHarness()
        try await harness.driveToRecording()
        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.useCase.state, .finishing)
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)

        harness.useCase.recordingDidFinish(endReason: nil)
        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(harness.link.resumeCount, 0)
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)

        harness.useCase.externalAdapterUseDidEnd()
        XCTAssertEqual(harness.link.resumeCount, 1)
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)
    }

    /// `.heldAfterUserStop(.awaitingLink)` のリンク待ち保持中に手動接続が始まると一時休止し、終了で再開されることを検証します。
    ///
    /// 責務: ユーザー切断後のリンク待ち状態での一時休止→再開の一連シナリオを確認します。
    func testHeldAwaitingLinkSuspendsOnExternalUseBeginAndResumesOnEnd() async throws {
        let harness = makeHarness()
        try await harness.driveToRecording()
        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: nil)))
        harness.useCase.recordingDidFinish(endReason: .userDisconnected)
        guard case .heldAfterUserStop(let watch) = harness.useCase.state,
              case .awaitingLink = watch.phase else {
            return XCTFail("リンク待ち保持へ遷移していません: \(harness.useCase.state)")
        }

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertEqual(harness.link.suspendCount, 1)
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)

        harness.useCase.externalAdapterUseDidEnd()
        XCTAssertEqual(harness.link.resumeCount, 1)
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)
        guard case .heldAfterUserStop(let resumedWatch) = harness.useCase.state,
              case .awaitingLink = resumedWatch.phase else {
            return XCTFail("手動接続終了後もリンク待ち保持を維持するはずです: \(harness.useCase.state)")
        }
    }

    /// 一時休止中の手動接続が同一アダプターの `.userDisconnected` で終わった場合、リンク待ち抑止へ移りつつリンクを再開します。
    ///
    /// 責務: `shouldHoldAfterExternalUserStop` と `resumeFromExternalUse()` が競合せず両立することを確認します。
    func testExternalUserDisconnectWhileSuspendedEntersHeldAwaitingLinkAndResumes() {
        let harness = makeHarness()
        harness.startSignedIn()
        harness.link.emit(.connecting)

        harness.useCase.externalAdapterUseDidBegin()
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)

        let endpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.blePreference.systemIdentifier,
            displayName: F.blePreference.displayName
        )
        harness.useCase.externalAdapterUseDidEnd(recordingEndReason: .userDisconnected, endpoint: endpoint)

        XCTAssertEqual(
            harness.useCase.state,
            .heldAfterUserStop(.awaitingLink(userStoppedAt: harness.clock.now))
        )
        XCTAssertEqual(harness.link.resumeCount, 1)
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)
    }
}
