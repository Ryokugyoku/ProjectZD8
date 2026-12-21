#if os(iOS) || os(macOS)
import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `ExternalAccessoryAdapterLink` の前面再照合・一時休止/再開・停止処理を検証します。
@MainActor
final class ExternalAccessoryAdapterLinkControlTests: XCTestCase {
    nonisolated private static let targetID = "external-accessory:obdlink-mx-plus"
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

    /// `setForeground(true)` が `.awaitingPeripheral` でのみ再照合し、通知取り逃しを補完することを検証します。
    ///
    /// 責務: 待機中の前面復帰再照合と、背面・休止中・`.connecting` 時の無操作を確認します。
    func testSetForegroundReconcilesOnlyWhenAwaitingAndNotSuspended() {
        let link = makeLink()
        defer { link.stop() }
        link.start(preference: makePreference())
        XCTAssertEqual(link.state, .awaitingPeripheral)

        link.setForeground(false)
        XCTAssertEqual(link.state, .awaitingPeripheral)

        role.connectedCandidates = [makeCandidate()]
        link.setForeground(true)
        XCTAssertEqual(link.state, .connecting)
        XCTAssertEqual(role.openedSessions.count, 1)

        // `.connecting` 中の `setForeground(true)` は重複セッションを作らない
        link.setForeground(true)
        XCTAssertEqual(role.openedSessions.count, 1)
    }

    /// `suspendForExternalUse` が `.ready` では休止せず、`.connecting`/`.awaitingPeripheral`/回復可能切断で同期休止し、`resumeFromExternalUse` で再開することを検証します。
    ///
    /// 責務: 休止対象状態の境界、セッション同期クローズ、および再開動作を確認します。
    func testSuspendAndResumeForExternalUseBehavior() async throws {
        let readyLink = makeLink()
        defer { readyLink.stop() }
        role.connectedCandidates = [makeCandidate()]
        readyLink.start(preference: makePreference())
        try XCTUnwrap(role.openedSessions.first).emit(.opened)
        readyLink.suspendForExternalUse()
        XCTAssertFalse(readyLink.isSuspendedForExternalUse)
        XCTAssertEqual(readyLink.state, .ready)

        role = ExternalAccessoryLinkRoleFake()
        let connectingLink = makeLink()
        defer { connectingLink.stop() }
        role.connectedCandidates = [makeCandidate()]
        connectingLink.start(preference: makePreference())
        let session = try XCTUnwrap(role.openedSessions.first)
        XCTAssertEqual(connectingLink.state, .connecting)

        connectingLink.suspendForExternalUse()
        XCTAssertTrue(connectingLink.isSuspendedForExternalUse)
        XCTAssertEqual(connectingLink.state, .idle)
        XCTAssertEqual(session.closeCount, 1)
        XCTAssertEqual(role.calls.last, .stopMonitoring)
        XCTAssertTrue(sleepController.activeIndices.isEmpty)
        XCTAssertNotNil(connectingLink.activePreference)

        let callsCount = role.calls.count
        connectingLink.suspendForExternalUse()
        connectingLink.setForeground(true)
        role.emit(.didConnect(makeCandidate()))
        XCTAssertEqual(role.calls.count, callsCount)

        connectingLink.resumeFromExternalUse()
        XCTAssertFalse(connectingLink.isSuspendedForExternalUse)
        XCTAssertEqual(connectingLink.state, .connecting)
        XCTAssertEqual(role.openedSessions.count, 2)

        let countBeforeRedundantResume = role.openedSessions.count
        connectingLink.resumeFromExternalUse()
        XCTAssertEqual(role.openedSessions.count, countBeforeRedundantResume)
    }

    /// 回復可能な `.retryLimitExceeded` 終端状態でも外部休止が可能で、`resumeFromExternalUse()` で監視を再開始することを検証します。
    ///
    /// 責務: `canSuspendForExternalUse` の `.retryLimitExceeded` 許可契約と休止→再開遷移を確認します。
    func testSuspendAndResumeFromRetryLimitExceeded() {
        let link = makeLink(maximumConsecutiveReconnects: 0)
        defer { link.stop() }
        role.connectedCandidates = [makeCandidate()]
        role.sessionFactory = { _, _ in nil }

        link.start(preference: makePreference())
        XCTAssertEqual(link.state, .disconnected(.retryLimitExceeded))

        link.suspendForExternalUse()
        XCTAssertTrue(link.isSuspendedForExternalUse)
        XCTAssertEqual(link.state, .idle)
        XCTAssertNotNil(link.activePreference)

        role.sessionFactory = nil
        link.resumeFromExternalUse()
        XCTAssertFalse(link.isSuspendedForExternalUse)
        XCTAssertEqual(link.state, .connecting)
        XCTAssertEqual(role.openedSessions.count, 1)
    }

    /// `stop()` が監視停止・セッションクローズ・待機書込 `.stopped` 終了・設定クリアを同期的に行うことを検証します。
    ///
    /// 責務: 休止中の `stop()` 後に `resumeFromExternalUse()` が無操作になることも含めて確認します。
    func testStopClearsResourcesSuspensionAndPendingWrites() async throws {
        let link = makeLink()
        role.connectedCandidates = [makeCandidate()]
        link.start(preference: makePreference())
        let session = try XCTUnwrap(role.openedSessions.first)
        session.writeHandler = { _ in 0 }
        session.emit(.opened)

        let writeAttempt = BLEWriteAttemptRecorder { try await link.write(Data([1, 2])) }
        try await BLEBoundedWaiter.waitUntil("送信待機") { session.writeCalls.count == 1 }

        link.stop()
        try await BLEBoundedWaiter.waitUntil("書込stopped完了") { writeAttempt.isFinished }

        XCTAssertEqual(writeAttempt.outcome, .failed(.stopped))
        XCTAssertEqual(session.closeCount, 1)
        XCTAssertEqual(link.state, .idle)
        XCTAssertNil(link.activePreference)
        XCTAssertNil(link.targetIdentifier)
        XCTAssertFalse(link.isSuspendedForExternalUse)

        role.connectedCandidates = []
        link.start(preference: makePreference())
        link.suspendForExternalUse()
        XCTAssertTrue(link.isSuspendedForExternalUse)
        link.stop()
        XCTAssertFalse(link.isSuspendedForExternalUse)
        let callsBeforeResume = role.calls.count
        link.resumeFromExternalUse()
        XCTAssertEqual(role.calls.count, callsBeforeResume)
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
