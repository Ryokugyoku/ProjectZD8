import XCTest
@testable import ProjectZD8

/// `AdapterLinkSupervisionUseCase` の `currentLinkState` / `linkStateDidChange` 公開および前面・背面状態伝播を検証します。
@MainActor
final class AdapterLinkSupervisionUseCaseLinkControlTests: XCTestCase {
    private var harnesses: [AdapterLinkSupervisionHarness] = []

    override func tearDown() async throws {
        harnesses.forEach { $0.finishAllPending() }
        harnesses.removeAll()
        try await super.tearDown()
    }

    private func makeHarness() -> AdapterLinkSupervisionHarness {
        let harness = AdapterLinkSupervisionHarness()
        harnesses.append(harness)
        return harness
    }

    /// `currentLinkState` が常駐リンク状態に追従し、`linkStateDidChange` が変化時のみ通知されることを検証します。
    ///
    /// 責務: 監視 `state` が `.standby` のまま変わらない遷移（`.awaitingPeripheral` / `.connecting` 等）でも `linkStateDidChange` が発火し、同値再送は抑止されることを確認します。
    func testCurrentLinkStateAndLinkStateDidChangeEmitOnlyWhenChanged() {
        let harness = makeHarness()
        var emittedLinkStates: [AdapterLinkState] = []
        harness.useCase.linkStateDidChange = { emittedLinkStates.append($0) }

        XCTAssertEqual(harness.useCase.currentLinkState, .idle)

        harness.startSignedIn()
        harness.link.emit(.awaitingPeripheral)
        harness.link.emit(.awaitingPeripheral)
        harness.link.emit(.connecting)
        harness.link.emit(.discovering)
        harness.link.emit(.disconnected(.peripheralDisconnected(errorDescription: "drop")))

        XCTAssertEqual(harness.useCase.state, .standby)
        XCTAssertEqual(
            emittedLinkStates,
            [
                .awaitingPeripheral,
                .connecting,
                .discovering,
                .disconnected(.peripheralDisconnected(errorDescription: "drop"))
            ]
        )
        XCTAssertEqual(
            harness.useCase.currentLinkState,
            .disconnected(.peripheralDisconnected(errorDescription: "drop"))
        )
    }

    /// `appDidBecomeActive()` と `appDidEnterBackground()` が `AdapterLinkPort.setForeground(_:)` へ伝播することを検証します。
    ///
    /// 責務: 監視の前面・背面通知がそのまま常駐リンクの前面フラグ制御へ渡ることを確認します。
    func testAppLifecycleForwardsForegroundStateToAdapterLink() {
        let harness = makeHarness()

        harness.useCase.appDidBecomeActive()
        harness.useCase.appDidEnterBackground()
        harness.useCase.appDidBecomeActive()

        XCTAssertEqual(harness.link.foregroundStates, [true, false, true])
    }
}
