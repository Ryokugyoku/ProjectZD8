#if os(iOS) || os(macOS)
import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `ExternalAccessoryAdapterLink` の起動・自動接続・切断回復・上限終端・再入ガード・外部休止を検証します。
@MainActor
final class ExternalAccessoryAdapterLinkTests: XCTestCase {
    nonisolated private static let targetID = "external-accessory:obdlink-mx-plus"
    nonisolated private static let otherID = "external-accessory:other-adapter"
    nonisolated private static let allowedProtocol = "com.obdlink.protocol"
    nonisolated private static let stepTimeout: Duration = .seconds(5)

    private var sleepController: BLEManualSleepController!
    private var role: ExternalAccessoryLinkRoleFake!

    /// 責務: テストごとに待機制御とロールフェイクを初期化します。
    override func setUp() async throws {
        try await super.setUp()
        sleepController = BLEManualSleepController()
        role = ExternalAccessoryLinkRoleFake()
    }

    /// 責務: 残存待機を解放します。
    override func tearDown() async throws {
        sleepController?.drain()
        sleepController = nil
        role = nil
        try await super.tearDown()
    }

    /// 非Classic・デモ・不正識別子・`stop()`後の再開始境界を検証します。
    ///
    /// 責務: 対象外設定での `.idle` 維持と休止解除、不正識別子での `.invalidIdentifier` 終端を確認します。
    func testStartExclusionsAndInvalidIdentifier() {
        let link = makeLink()
        defer { link.stop() }
        link.start(preference: makePreference())
        link.suspendForExternalUse()
        XCTAssertTrue(link.isSuspendedForExternalUse)

        let demoClassic = DefaultAdapterPreference(
            adapterID: "demo-classic",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "Demo Classic",
            systemIdentifier: DemoOBDAdapterIdentifierPolicy.bluetoothSystemIdentifiers[0]
        )
        let excluded = [
            DefaultAdapterPreference(
                adapterID: "ble",
                transportMode: .bluetooth,
                connectionTransport: .bluetoothLowEnergy,
                displayName: "BLE",
                systemIdentifier: "6F1D2C3B-4A59-4E68-8D7C-0123456789AB"
            ),
            DefaultAdapterPreference(
                adapterID: "usb",
                transportMode: .usb,
                connectionTransport: .serial,
                displayName: "USB",
                systemIdentifier: "/dev/cu.usbserial"
            ),
            demoClassic
        ]
        for pref in excluded {
            link.start(preference: pref)
            XCTAssertEqual(link.state, .idle, pref.adapterID)
            XCTAssertFalse(link.isSuspendedForExternalUse, pref.adapterID)
            XCTAssertNil(link.activePreference, pref.adapterID)
            XCTAssertNil(link.targetIdentifier, pref.adapterID)
        }

        link.start(preference: makePreference(systemIdentifier: "invalid-id"))
        XCTAssertEqual(link.state, .disconnected(.invalidIdentifier))
        XCTAssertNil(link.activePreference)
        XCTAssertNil(link.targetIdentifier)
        link.suspendForExternalUse()
        XCTAssertEqual(link.state, .disconnected(.invalidIdentifier))
    }

    /// 起動時に既接続の許可アクセサリーがあれば即座にセッションを開き、`.opened` で `.ready` と送受信可能へ進むことを検証します。
    ///
    /// 責務: 既接続候補照合・受信転送・書き込み転送・未準備時 `notReady` を確認します。
    func testStartWithConnectedAccessoryOpensSessionAndReachesReady() async throws {
        let link = makeLink()
        defer { link.stop() }
        var states: [AdapterLinkState] = []
        var received: [Data] = []
        link.stateDidChange = { states.append($0) }
        link.dataDidReceive = { received.append($0) }

        let notReadyWrite = BLEWriteAttemptRecorder { try await link.write(Data([0x01])) }
        try await BLEBoundedWaiter.waitUntil("未開始write拒否") { notReadyWrite.isFinished }
        XCTAssertEqual(notReadyWrite.outcome, .failed(.notReady))

        role.connectedCandidates = [makeCandidate()]
        link.start(preference: makePreference(systemIdentifier: "  \(Self.targetID)  "))

        XCTAssertEqual(link.state, .connecting)
        XCTAssertEqual(link.targetIdentifier, Self.targetID)
        XCTAssertEqual(role.calls, [
            .stopMonitoring,
            .startMonitoring,
            .openSession(systemIdentifier: Self.targetID, protocolString: Self.allowedProtocol)
        ])
        let session = try XCTUnwrap(role.openedSessions.first)
        XCTAssertEqual(session.openCount, 1)

        // `.ready` 前は受信と空間通知を無視
        session.emit(.bytesReceived(Data([0xFF])))
        session.emit(.spaceAvailable)
        XCTAssertEqual(received, [])

        session.emit(.opened)
        XCTAssertEqual(link.state, .ready)
        XCTAssertEqual(states, [.connecting, .ready])
        XCTAssertTrue(sleepController.activeIndices.isEmpty)

        session.emit(.bytesReceived(Data([0x41, 0x0C])))
        XCTAssertEqual(received, [Data([0x41, 0x0C])])

        let readyWrite = BLEWriteAttemptRecorder { try await link.write(Data("ATZ\r".utf8)) }
        try await BLEBoundedWaiter.waitUntil("書込完了") { readyWrite.isFinished }
        XCTAssertEqual(readyWrite.outcome, .succeeded)
        XCTAssertEqual(session.writeCalls, [Data("ATZ\r".utf8)])
    }

    /// 起動時に未接続または条件不一致なら `.awaitingPeripheral` で待機し、`.didConnect` で自動接続することを検証します。
    ///
    /// 責務: 非接続・別ID・許可外プロトコルの除外と対象 `.didConnect` での接続開始を確認します。
    func testAwaitsAccessoryAndAutoConnectsOnMatchingDidConnect() {
        let link = makeLink()
        defer { link.stop() }
        role.connectedCandidates = [
            makeCandidate(systemIdentifier: Self.targetID, isConnected: false),
            makeCandidate(systemIdentifier: Self.otherID, isConnected: true),
            makeCandidate(systemIdentifier: Self.targetID, protocolStrings: ["com.other.proto"], isConnected: true)
        ]

        link.start(preference: makePreference())
        XCTAssertEqual(link.state, .awaitingPeripheral)
        XCTAssertTrue(role.openedSessions.isEmpty)

        // 他ID接続通知は無視
        role.emit(.didConnect(makeCandidate(systemIdentifier: Self.otherID, isConnected: true)))
        XCTAssertEqual(link.state, .awaitingPeripheral)

        let matched = makeCandidate(systemIdentifier: Self.targetID, isConnected: true)
        role.connectedCandidates = [matched]
        role.emit(.didConnect(matched))
        XCTAssertEqual(link.state, .connecting)
        XCTAssertEqual(role.openedSessions.count, 1)
    }

    /// `.didDisconnect` はリトライ上限を消費せずにセッションを閉じ、切断通知後に `.awaitingPeripheral` へ戻ることを検証します。
    ///
    /// 責務: 正常離脱時の待機中書込 `.linkLost` 失敗・他ID切断無視・上限0でも再接続できることを確認します。
    func testDidDisconnectReturnsToAwaitingWithoutConsumingRetryLimit() async throws {
        let link = makeLink(maximumConsecutiveReconnects: 0)
        defer { link.stop() }
        var states: [AdapterLinkState] = []
        link.stateDidChange = { states.append($0) }

        let candidate = makeCandidate()
        role.connectedCandidates = [candidate]
        link.start(preference: makePreference())
        let session1 = try XCTUnwrap(role.openedSessions.first)
        session1.writeHandler = { _ in 0 }
        session1.emit(.opened)

        let pendingWrite = BLEWriteAttemptRecorder { try await link.write(Data([1, 2])) }
        try await BLEBoundedWaiter.waitUntil("送信待機") { session1.writeCalls.count == 1 }

        // 他ID切断は無視
        role.emit(.didDisconnect(systemIdentifier: Self.otherID))
        XCTAssertEqual(link.state, .ready)

        role.connectedCandidates = []
        role.emit(.didDisconnect(systemIdentifier: Self.targetID))
        try await BLEBoundedWaiter.waitUntil("書込失敗") { pendingWrite.isFinished }

        XCTAssertEqual(pendingWrite.outcome, .failed(.linkLost))
        XCTAssertEqual(session1.closeCount, 1)
        XCTAssertEqual(link.state, .awaitingPeripheral)
        XCTAssertEqual(states.suffix(2), [.disconnected(.peripheralDisconnected(errorDescription: nil)), .awaitingPeripheral])

        // リトライ上限0でも正常切断後なら再接続できる
        role.connectedCandidates = [candidate]
        role.emit(.didConnect(candidate))
        XCTAssertEqual(link.state, .connecting)
        let session2 = try XCTUnwrap(role.openedSessions.last)
        session2.emit(.opened)
        XCTAssertEqual(link.state, .ready)
    }

    /// セッション生成失敗・開通失敗の連続で `.retryLimitExceeded` に到達し、リンク内の自動再起動が止まることを検証します。
    ///
    /// 責務: `maximumConsecutiveReconnects` 回数通りの再試行、`stopMonitoring()`、および後続イベント無視を確認します。
    func testConsecutiveFailuresReachRetryLimitExceededAndStopAutoRetry() {
        let link = makeLink(maximumConsecutiveReconnects: 2)
        defer { link.stop() }
        var states: [AdapterLinkState] = []
        link.stateDidChange = { states.append($0) }

        role.connectedCandidates = [makeCandidate()]
        role.sessionFactory = { _, _ in nil }
        link.start(preference: makePreference())

        // 初回失敗 + 再試行2回 = 計3回 openSession 後に retryLimitExceeded
        let openCalls = role.calls.filter {
            if case .openSession = $0 { return true }
            return false
        }
        XCTAssertEqual(openCalls.count, 3)
        XCTAssertEqual(link.state, .disconnected(.retryLimitExceeded))
        XCTAssertEqual(role.calls.last, .stopMonitoring)
        XCTAssertEqual(states.last, .disconnected(.retryLimitExceeded))

        // retryLimitExceeded 到達後は前面復帰やイベントで自動再起動しない
        link.setForeground(true)
        role.emit(.didConnect(makeCandidate()))
        XCTAssertEqual(link.state, .disconnected(.retryLimitExceeded))
    }

    /// セッションオープン期限切れ・ストリーム失敗/終端・書込停滞タイムアウトと、`.ready` による失敗数リセットを検証します。
    ///
    /// 責務: `.connectionFailed` / `.peripheralDisconnected` / `.writeTimedOut` 各理由の連続計数と回復を確認します。
    func testTimeoutsAndStreamFailuresCountRetriesAndReadyResetsCounter() async throws {
        let link = makeLink(maximumConsecutiveReconnects: 1)
        defer { link.stop() }
        var states: [AdapterLinkState] = []
        link.stateDidChange = { states.append($0) }

        role.connectedCandidates = [makeCandidate()]
        link.start(preference: makePreference())
        try await BLEBoundedWaiter.waitUntil("オープン期限設定") { sleepController.activeIndices.count == 1 }

        // 1回目: オープン期限切れ -> connectionFailed 1回目 (再試行残1)
        sleepController.fire(try XCTUnwrap(sleepController.activeIndices.first))
        try await BLEBoundedWaiter.waitUntil("2回目セッション生成") { role.openedSessions.count == 2 }
        XCTAssertTrue(states.contains(.disconnected(.connectionFailed(errorDescription: "ExternalAccessory session open timed out."))))

        // 2回目セッションが ready に到達して失敗数リセット
        let session2 = try XCTUnwrap(role.openedSessions.last)
        session2.writeHandler = { _ in 0 }
        session2.emit(.opened)
        XCTAssertEqual(link.state, .ready)

        // 書込停滞タイムアウト -> writeTimedOut (リセット後なので再試行残1あり、セッション3へ)
        let writeAttempt = BLEWriteAttemptRecorder { try await link.write(Data([0x22])) }
        try await BLEBoundedWaiter.waitUntil("書込停滞期限") {
            session2.writeCalls.count == 1 && sleepController.requestCount == 3
        }
        sleepController.fire(2)
        try await BLEBoundedWaiter.waitUntil("書込タイムアウト") { writeAttempt.isFinished }
        XCTAssertEqual(writeAttempt.outcome, .failed(.timedOut))
        XCTAssertTrue(states.contains(.disconnected(.writeTimedOut)))
        XCTAssertEqual(role.openedSessions.count, 3)

        // 3回目セッションでストリーム終端 -> connecting 中のため connectionFailed -> 上限超過
        role.openedSessions[2].emit(.failed(errorDescription: "stream broken"))
        XCTAssertEqual(link.state, .disconnected(.retryLimitExceeded))
    }

    /// `.ready` 中の `.ended` 通知が `.peripheralDisconnected` として扱われることを検証します。
    ///
    /// 責務: `.connecting` 中と `.ready` 中で `handleSessionTermination` の切断理由が切り替わることを確認します。
    func testSessionEndedWhileReadyReportsPeripheralDisconnected() throws {
        let link = makeLink(maximumConsecutiveReconnects: 0)
        defer { link.stop() }
        var states: [AdapterLinkState] = []
        link.stateDidChange = { states.append($0) }

        role.connectedCandidates = [makeCandidate()]
        link.start(preference: makePreference())
        let session = try XCTUnwrap(role.openedSessions.first)
        session.emit(.opened)
        session.emit(.ended)

        XCTAssertTrue(states.contains(.disconnected(.peripheralDisconnected(errorDescription: nil))))
        XCTAssertEqual(link.state, .disconnected(.retryLimitExceeded))
    }

    /// 古いセッションからの遅延イベントが世代不一致で破棄されることを検証します。
    ///
    /// 責務: 再接続後または `stop()` 後に旧セッションの `.opened` / `.bytesReceived` / `.failed` を無視することを確認します。
    func testStaleSessionDelayedEventsAreDiscarded() throws {
        let link = makeLink(maximumConsecutiveReconnects: 2)
        defer { link.stop() }
        var received: [Data] = []
        link.dataDidReceive = { received.append($0) }

        role.connectedCandidates = [makeCandidate()]
        link.start(preference: makePreference())
        let staleSession = try XCTUnwrap(role.openedSessions.first)
        staleSession.emit(.failed(errorDescription: "drop"))

        let activeSession = try XCTUnwrap(role.openedSessions.last)
        XCTAssertFalse(staleSession === activeSession)

        // 旧セッションの遅延イベントは無視される
        staleSession.emit(.opened)
        staleSession.emit(.bytesReceived(Data([0x99])))
        staleSession.emit(.failed(errorDescription: "late"))
        XCTAssertEqual(link.state, .connecting)
        XCTAssertEqual(received, [])

        activeSession.emit(.opened)
        activeSession.emit(.spaceAvailable)
        XCTAssertEqual(link.state, .ready)
    }

    /// `stateDidChange` からの同期再入（`stop()` / `suspendForExternalUse()`）で不整合が起きないことを検証します。
    ///
    /// 責務: `beginSession`・`handleAccessoryDisconnected`・`handleSessionFailure` の世代ガードを確認します。
    func testSynchronousReentrancyFromStateDidChangeGuardsTransitions() throws {
        // 1. beginSession 中の .connecting 通知で stop() が再入
        let stopOnConnecting = makeLink()
        defer { stopOnConnecting.stop() }
        stopOnConnecting.stateDidChange = { state in
            if state == .connecting { stopOnConnecting.stop() }
        }
        role.connectedCandidates = [makeCandidate()]
        stopOnConnecting.start(preference: makePreference())
        XCTAssertEqual(stopOnConnecting.state, .idle)
        XCTAssertEqual(role.openedSessions.first?.openCount, 0)
        XCTAssertTrue(sleepController.activeIndices.isEmpty)

        // 2. handleAccessoryDisconnected 中に suspendForExternalUse() が再入
        role = ExternalAccessoryLinkRoleFake()
        let suspendOnDisconnect = makeLink()
        defer { suspendOnDisconnect.stop() }
        role.connectedCandidates = [makeCandidate()]
        suspendOnDisconnect.start(preference: makePreference())
        try XCTUnwrap(role.openedSessions.first).emit(.opened)
        suspendOnDisconnect.stateDidChange = { state in
            if case .disconnected = state { suspendOnDisconnect.suspendForExternalUse() }
        }
        role.emit(.didDisconnect(systemIdentifier: Self.targetID))
        XCTAssertEqual(suspendOnDisconnect.state, .idle)
        XCTAssertTrue(suspendOnDisconnect.isSuspendedForExternalUse)

        // 3. handleSessionFailure 中に stop() が再入
        role = ExternalAccessoryLinkRoleFake()
        let stopOnFailure = makeLink(maximumConsecutiveReconnects: 2)
        defer { stopOnFailure.stop() }
        role.connectedCandidates = [makeCandidate()]
        stopOnFailure.start(preference: makePreference())
        stopOnFailure.stateDidChange = { state in
            if case .disconnected = state { stopOnFailure.stop() }
        }
        try XCTUnwrap(role.openedSessions.first).emit(.failed(errorDescription: "err"))
        XCTAssertEqual(stopOnFailure.state, .idle)
        XCTAssertEqual(role.openedSessions.count, 1)
    }

    private func makeLink(maximumConsecutiveReconnects: Int = 3) -> ExternalAccessoryAdapterLink {
        ExternalAccessoryAdapterLink(
            role: role,
            matchingProtocol: { protocols in
                protocols.first { $0 == Self.allowedProtocol }
            },
            limits: BLEAdapterLinkLimits(
                maximumConsecutiveReconnects: maximumConsecutiveReconnects,
                discoveryStepTimeout: Self.stepTimeout
            ),
            sleep: sleepController.sleep
        )
    }

    private func makePreference(systemIdentifier: String = targetID) -> DefaultAdapterPreference {
        DefaultAdapterPreference(
            adapterID: "classic-test",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: systemIdentifier
        )
    }

    private func makeCandidate(
        systemIdentifier: String = targetID,
        protocolStrings: [String] = [allowedProtocol],
        isConnected: Bool = true
    ) -> ExternalAccessoryCandidate {
        ExternalAccessoryCandidate(
            systemIdentifier: systemIdentifier,
            displayName: "OBDLink MX+",
            protocolStrings: protocolStrings,
            isConnected: isConnected
        )
    }
}
#endif
