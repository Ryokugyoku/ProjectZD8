#if os(iOS) || os(macOS)
import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `RoutingAdapterLink` の BLE/Classic 切替順序・非アクティブ遮断・`.idle` 一意性・委譲を検証します。
@MainActor
final class RoutingAdapterLinkTests: XCTestCase {
    private var bleLink: RoutingSpyAdapterLink!
    private var classicLink: RoutingSpyAdapterLink!
    private var timeline: [String] = []

    /// 責務: テストごとにスパイリンクとタイムラインを初期化します。
    override func setUp() async throws {
        try await super.setUp()
        timeline = []
        bleLink = RoutingSpyAdapterLink(label: "ble")
        classicLink = RoutingSpyAdapterLink(label: "classic")
        bleLink.onCall = { [weak self] entry in self?.timeline.append(entry) }
        classicLink.onCall = { [weak self] entry in self?.timeline.append(entry) }
    }

    /// 未開始時の状態・識別子・休止状態・`write` の `.notReady`・無操作委譲を検証します。
    ///
    /// 責務: アクティブリンクがない初期状態での各プロパティと安全な境界動作を確認します。
    func testInitialIdleStateAndWriteThrowsNotReady() async throws {
        let router = makeRouter()
        XCTAssertEqual(router.state, .idle)
        XCTAssertNil(router.activeTransport)
        XCTAssertNil(router.targetSystemIdentifier)
        XCTAssertNil(router.activePreference)
        XCTAssertFalse(router.isSuspendedForExternalUse)

        router.setForeground(true)
        router.suspendForExternalUse()
        router.resumeFromExternalUse()
        XCTAssertTrue(timeline.isEmpty)

        let writeAttempt = BLEWriteAttemptRecorder { try await router.write(Data([0x01])) }
        try await BLEBoundedWaiter.waitUntil("未開始write") { writeAttempt.isFinished }
        XCTAssertEqual(writeAttempt.outcome, .failed(.notReady))
    }

    /// BLE・Classic それぞれの起動で対応リンクが選択され、識別子・設定・受信・書込が接続されることを検証します。
    ///
    /// 責務: BLE と Classic の起動、オプションの設定クロージャ有無の双方での `activePreference` 解決を確認します。
    func testStartBLEAndClassicPropagatePropertiesDataAndWrites() async throws {
        let router = makeRouter(withPreferenceClosures: false)
        var states: [AdapterLinkState] = []
        var received: [Data] = []
        router.stateDidChange = { states.append($0) }
        router.dataDidReceive = { received.append($0) }

        let blePref = makeBLEPreference()
        router.start(preference: blePref)
        XCTAssertEqual(router.activeTransport, .bluetoothLowEnergy)
        XCTAssertEqual(router.targetSystemIdentifier, blePref.systemIdentifier)
        XCTAssertEqual(router.activePreference, blePref)
        XCTAssertEqual(router.state, .awaitingPeripheral)

        bleLink.emitState(.ready)
        bleLink.emitData(Data([0xAA]))
        try await router.write(Data([0x01]))
        XCTAssertEqual(received, [Data([0xAA])])
        XCTAssertEqual(bleLink.calls.last, .write(Data([0x01])))

        let routerWithClosures = makeRouter(withPreferenceClosures: true)
        let classicPref = makeClassicPreference()
        routerWithClosures.start(preference: classicPref)
        XCTAssertEqual(routerWithClosures.activeTransport, .bluetoothClassic)
        XCTAssertEqual(routerWithClosures.targetSystemIdentifier, classicPref.systemIdentifier)
        XCTAssertEqual(routerWithClosures.activePreference, classicPref)
        try await routerWithClosures.write(Data([0x02]))
        XCTAssertEqual(classicLink.calls.last, .write(Data([0x02])))
        XCTAssertEqual(states, [.awaitingPeripheral, .ready])
    }

    /// BLE ⇔ Classic 切替時は必ず旧リンクの `stop()` が先に完了してから新リンクが `start()` され、`.idle` を外部へ漏らさないことを検証します。
    ///
    /// 責務: 切替順序・同一方式再開始時の非停止・前面状態 `isForeground` 引継ぎ・切替中 `.idle` 非漏洩を確認します。
    func testTransportSwitchStopsPreviousLinkBeforeStartingNextAndPreservesForeground() {
        let router = makeRouter()
        var states: [AdapterLinkState] = []
        router.stateDidChange = { states.append($0) }
        let blePref = makeBLEPreference()
        let classicPref = makeClassicPreference()

        router.setForeground(true)
        router.start(preference: blePref)
        timeline.removeAll()

        // 同一方式の再開始では stop() を挟まない
        router.start(preference: blePref)
        XCTAssertEqual(timeline, ["ble.setForeground(true)", "ble.start"])

        // BLE(.ready) -> Classic(.awaitingPeripheral) 切替では ble.stop が classic.start より先かつ .idle が漏れない
        bleLink.emitState(.ready)
        timeline.removeAll()
        states.removeAll()
        router.start(preference: classicPref)
        XCTAssertEqual(timeline, [
            "ble.stop",
            "classic.setForeground(true)",
            "classic.start"
        ])
        XCTAssertEqual(router.activeTransport, .bluetoothClassic)
        XCTAssertEqual(states, [.awaitingPeripheral])
        XCTAssertFalse(states.contains(.idle))

        // Classic -> BLE 切替では classic.stop が ble.start より先かつ .idle が漏れない
        classicLink.emitState(.ready)
        timeline.removeAll()
        states.removeAll()
        router.start(preference: blePref)
        XCTAssertEqual(timeline, [
            "classic.stop",
            "ble.setForeground(true)",
            "ble.start"
        ])
        XCTAssertEqual(router.activeTransport, .bluetoothLowEnergy)
        XCTAssertEqual(states, [.awaitingPeripheral])
        XCTAssertFalse(states.contains(.idle))
    }

    /// 非アクティブ側リンクからの状態変化・受信データコールバックが遮断されることを検証します。
    ///
    /// 責務: 切替後に旧リンクから遅延して届いた `stateDidChange` / `dataDidReceive` が無視されることを確認します。
    func testInactiveLinkCallbacksAreBlocked() {
        let router = makeRouter()
        var states: [AdapterLinkState] = []
        var received: [Data] = []
        router.stateDidChange = { states.append($0) }
        router.dataDidReceive = { received.append($0) }

        router.start(preference: makeClassicPreference())
        states.removeAll()

        // 非アクティブな BLE 側からの通知は遮断される
        bleLink.emitState(.ready)
        bleLink.emitData(Data([0xDE, 0xAD]))
        XCTAssertTrue(states.isEmpty)
        XCTAssertTrue(received.isEmpty)
        XCTAssertEqual(router.state, .awaitingPeripheral)

        // アクティブな Classic 側からの通知は通る
        classicLink.emitState(.ready)
        classicLink.emitData(Data([0xBE, 0xEF]))
        XCTAssertEqual(states, [.ready])
        XCTAssertEqual(received, [Data([0xBE, 0xEF])])
    }

    /// `stop()` および非対象設定（Serial/デモ）開始時に旧リンクが停止し、`.idle` 通知が重複発火しないことを検証します。
    ///
    /// 責務: 同値 `.idle` 遷移抑止と Serial/Demo 設定時のアクティブ解除を確認します。
    func testStopAndUnsupportedPreferenceEmitIdleAtMostOnce() {
        let router = makeRouter()
        var states: [AdapterLinkState] = []
        router.stateDidChange = { states.append($0) }

        // 初期 .idle での stop() は重複通知しない
        router.stop()
        XCTAssertTrue(states.isEmpty)

        router.start(preference: makeClassicPreference())
        XCTAssertEqual(states, [.awaitingPeripheral])

        router.stop()
        XCTAssertEqual(states, [.awaitingPeripheral, .idle])
        XCTAssertNil(router.activeTransport)
        XCTAssertNil(router.targetSystemIdentifier)
        XCTAssertNil(router.activePreference)

        // 2回目の stop() は通知しない
        router.stop()
        XCTAssertEqual(states, [.awaitingPeripheral, .idle])

        // Serial / Demo 開始時は旧リンクを stop() して .idle に戻る
        let serialPref = DefaultAdapterPreference(
            adapterID: "usb",
            transportMode: .usb,
            connectionTransport: .serial,
            displayName: "USB",
            systemIdentifier: "/dev/cu.usbserial"
        )
        let demoPref = DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate)
        for unsupported in [serialPref, demoPref] {
            router.start(preference: makeBLEPreference())
            states.removeAll()
            router.start(preference: unsupported)
            XCTAssertEqual(router.state, .idle, unsupported.adapterID)
            XCTAssertEqual(states, [.idle], unsupported.adapterID)
            XCTAssertNil(router.activeTransport, unsupported.adapterID)
        }
    }

    /// `isSuspendedForExternalUse`・`suspendForExternalUse`・`resumeFromExternalUse`・`setForeground` がアクティブリンクへ委譲されることを検証します。
    ///
    /// 責務: 休止状態プロパティの参照先と各制御メソッドの委譲を確認します。
    func testControlMethodsAndSuspensionDelegateToActiveLink() {
        let router = makeRouter()
        router.start(preference: makeClassicPreference())

        router.setForeground(false)
        XCTAssertEqual(classicLink.calls.last, .setForeground(false))

        router.suspendForExternalUse()
        XCTAssertTrue(router.isSuspendedForExternalUse)
        XCTAssertEqual(router.state, .idle)
        XCTAssertTrue(classicLink.calls.contains(.suspend))

        router.resumeFromExternalUse()
        XCTAssertFalse(router.isSuspendedForExternalUse)
        XCTAssertEqual(router.state, .awaitingPeripheral)
        XCTAssertTrue(classicLink.calls.contains(.resume))
    }

    private func makeRouter(withPreferenceClosures: Bool = true) -> RoutingAdapterLink {
        if withPreferenceClosures {
            return RoutingAdapterLink(
                bleLink: bleLink,
                classicLink: classicLink,
                bleTargetSystemIdentifier: { [weak self] in self?.bleLink.targetSystemIdentifier },
                classicTargetSystemIdentifier: { [weak self] in self?.classicLink.targetSystemIdentifier },
                bleActivePreference: { [weak self] in self?.bleLink.activePreference },
                classicActivePreference: { [weak self] in self?.classicLink.activePreference }
            )
        }
        return RoutingAdapterLink(
            bleLink: bleLink,
            classicLink: classicLink,
            bleTargetSystemIdentifier: { [weak self] in self?.bleLink.targetSystemIdentifier },
            classicTargetSystemIdentifier: { [weak self] in self?.classicLink.targetSystemIdentifier }
        )
    }

    private func makeBLEPreference() -> DefaultAdapterPreference {
        DefaultAdapterPreference(
            adapterID: "ble-1",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "OBDLink CX",
            systemIdentifier: "6F1D2C3B-4A59-4E68-8D7C-0123456789AB"
        )
    }

    private func makeClassicPreference() -> DefaultAdapterPreference {
        DefaultAdapterPreference(
            adapterID: "classic-1",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "OBDLink MX+",
            systemIdentifier: "external-accessory:42"
        )
    }
}
#endif
