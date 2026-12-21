import Foundation
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `BLEAdapterLink` の前面・背面スキャン切替、外部使用時の一時休止・再開、非BLE防御ガードを検証します。
@MainActor
final class BLEAdapterLinkControlTests: XCTestCase {
    private typealias Harness = BLEAdapterLinkTestHarness

    /// Bluetooth Classic・USB シリアル・デモ BLE 設定が渡された場合、中央役を呼ばず `.idle` を維持し休止状態も解除します。
    ///
    /// 責務: 非BLEおよびデモ設定による常駐リンク誤起動防止と `isSuspendedForExternalUse` のクリアを確認します。
    func testStartWithNonBLEOrDemoPreferenceRemainsIdleAndClearsSuspension() {
        let excludedPreferences = [
            DefaultAdapterPreference(
                adapterID: "classic-id",
                transportMode: .bluetooth,
                connectionTransport: .bluetoothClassic,
                displayName: "OBDLink MX+",
                systemIdentifier: "external-accessory:42"
            ),
            DefaultAdapterPreference(
                adapterID: "usb-id",
                transportMode: .usb,
                connectionTransport: .serial,
                displayName: "USB OBD",
                systemIdentifier: "/dev/cu.usbserial"
            ),
            DefaultAdapterPreference(adapter: DemoOBDAdapter.bluetoothCandidate)
        ]

        for preference in excludedPreferences {
            let harness = Harness()
            defer { harness.tearDown() }
            harness.start()
            harness.link.suspendForExternalUse()
            XCTAssertTrue(harness.link.isSuspendedForExternalUse)
            let callsBeforeStart = harness.central.calls

            harness.link.start(preference: preference)

            XCTAssertEqual(harness.central.calls, callsBeforeStart, "\(preference.adapterID)")
            XCTAssertEqual(harness.link.state, .idle, "\(preference.adapterID)")
            XCTAssertFalse(harness.link.isSuspendedForExternalUse, "\(preference.adapterID)")
            XCTAssertNil(harness.link.activePreference, "\(preference.adapterID)")
            XCTAssertNil(harness.link.targetIdentifier, "\(preference.adapterID)")
        }
    }

    /// 前面では `withServices: nil`、背面では `serviceUUIDs` でスキャンし、`setForeground(_:)` で `stopScan()` 先行のうえ切り替えます。
    ///
    /// 責務: 前面・背面切替時のスキャン引数と停止先行手順を確認します。
    func testForegroundAndBackgroundToggleSwitchesScanServicesAfterStoppingScan() {
        let harness = Harness()
        defer { harness.tearDown() }

        harness.link.setForeground(true)
        harness.start()
        XCTAssertEqual(harness.central.calls.last, .scanForPeripherals(nil))
        XCTAssertEqual(harness.link.state, .awaitingPeripheral)

        let countBeforeBackground = harness.central.calls.count
        harness.link.setForeground(false)
        XCTAssertEqual(
            Array(harness.central.calls.dropFirst(countBeforeBackground)),
            [
                .stopScan,
                .retrieveConnectedPeripherals(Harness.supportedServiceUUIDs),
                .retrievePeripherals([Harness.targetIdentifier]),
                .scanForPeripherals(Harness.supportedServiceUUIDs)
            ]
        )

        let countBeforeForeground = harness.central.calls.count
        harness.link.setForeground(true)
        XCTAssertEqual(
            Array(harness.central.calls.dropFirst(countBeforeForeground)),
            [
                .stopScan,
                .retrieveConnectedPeripherals(Harness.supportedServiceUUIDs),
                .retrievePeripherals([Harness.targetIdentifier]),
                .scanForPeripherals(nil)
            ]
        )
    }

    /// 同値変更・電源未投入・非スキャン段階では `setForeground(_:)` が `stopScan()` や再探索を行わないことを検証します。
    ///
    /// 責務: 無駄な再スキャン抑止と、電源投入後に最新の前面状態が反映されることを確認します。
    func testSetForegroundIgnoresSameValueNonPoweredOnAndNonScanningPhases() {
        let sameValueHarness = Harness()
        defer { sameValueHarness.tearDown() }
        sameValueHarness.start()
        let initialCallCount = sameValueHarness.central.calls.count
        sameValueHarness.link.setForeground(false)
        XCTAssertEqual(sameValueHarness.central.calls.count, initialCallCount)

        sameValueHarness.link.setForeground(true)
        let afterForegroundCount = sameValueHarness.central.calls.count
        sameValueHarness.link.setForeground(true)
        XCTAssertEqual(sameValueHarness.central.calls.count, afterForegroundCount)

        let powerOffHarness = Harness(powerState: .poweredOff)
        defer { powerOffHarness.tearDown() }
        powerOffHarness.start()
        powerOffHarness.link.setForeground(true)
        XCTAssertEqual(powerOffHarness.central.calls, [])
        powerOffHarness.central.setPowerState(.poweredOn)
        XCTAssertEqual(powerOffHarness.central.calls.last, .scanForPeripherals(nil))

        let connectingHarness = Harness()
        defer { connectingHarness.tearDown() }
        connectingHarness.startConnectingViaRetrieve()
        let connectingCalls = connectingHarness.central.calls
        connectingHarness.link.setForeground(true)
        XCTAssertEqual(connectingHarness.central.calls, connectingCalls)
    }

    /// スキャン中に前面へ戻った際、OS キャッシュやシステム接続済みから対象が見つかれば再スキャンせず接続へ進みます。
    ///
    /// 責務: `setForeground(true)` 後の `beginConnectionProcedure()` が `targetResolver` の解決を優先することを確認します。
    func testSetForegroundWhileScanningPrefersRetrievedPeripheralOverRescan() {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.start()
        XCTAssertEqual(harness.link.state, .awaitingPeripheral)

        harness.central.retrieveResult = [harness.peripheral]
        let countBeforeForeground = harness.central.calls.count
        harness.link.setForeground(true)

        XCTAssertEqual(
            Array(harness.central.calls.dropFirst(countBeforeForeground)),
            [
                .stopScan,
                .retrieveConnectedPeripherals(Harness.supportedServiceUUIDs),
                .retrievePeripherals([Harness.targetIdentifier]),
                .connect(Harness.targetIdentifier)
            ]
        )
        XCTAssertEqual(harness.link.state, .connecting)
    }

    /// 進行中および回復可能な非 `.ready` 状態では競合停止副作用を伴って一時休止し、終了後に同じ設定で再開します。
    ///
    /// 責務: `stopScan()`/`cancelConnection` 実行、電源ONのみでの非再開、各状態からの期待遷移先への実再開を確認します。
    func testSuspendAndResumeFromExternalUseForActiveAndRecoverableStates() {
        let cases: [(String, (Harness) -> Void, [BLECentralRoleFake.Call], AdapterLinkState)] = [
            ("awaitingPeripheral", { $0.start() }, [.stopScan], .awaitingPeripheral),
            ("connecting", { $0.startConnectingViaRetrieve() }, [.cancelConnection(Harness.targetIdentifier)], .connecting),
            (
                "discovering",
                {
                    $0.startConnectingViaRetrieve()
                    $0.emitConnected()
                },
                [.cancelConnection(Harness.targetIdentifier)],
                .discovering
            ),
            (
                "disconnected.poweredOff",
                {
                    $0.start()
                    $0.central.setPowerState(.poweredOff)
                },
                [],
                .awaitingPeripheral
            ),
            (
                "disconnected.retryLimitExceeded",
                {
                    $0.startConnectingViaRetrieve()
                    $0.central.emit(.didFailToConnect($0.peripheral, errorDescription: nil))
                },
                [],
                .connecting
            )
        ]

        for (label, prepare, expectedAddedSuspendCalls, expectedResumedState) in cases {
            let maxReconnects = label == "disconnected.retryLimitExceeded" ? 0 : 3
            let harness = Harness(maximumConsecutiveReconnects: maxReconnects)
            defer { harness.tearDown() }
            prepare(harness)
            let callsBeforeSuspend = harness.central.calls.count

            harness.link.suspendForExternalUse()
            XCTAssertTrue(harness.link.isSuspendedForExternalUse, label)
            XCTAssertEqual(harness.link.state, .idle, label)
            XCTAssertNotNil(harness.link.activePreference, label)
            XCTAssertEqual(Array(harness.central.calls.dropFirst(callsBeforeSuspend)), expectedAddedSuspendCalls, label)

            let callsAfterFirstSuspend = harness.central.calls
            harness.link.suspendForExternalUse()
            XCTAssertEqual(harness.central.calls, callsAfterFirstSuspend, label)

            harness.central.setPowerState(.poweredOn)
            XCTAssertEqual(harness.link.state, .idle, label)
            XCTAssertTrue(harness.link.isSuspendedForExternalUse, label)

            harness.link.resumeFromExternalUse()
            XCTAssertFalse(harness.link.isSuspendedForExternalUse, label)
            XCTAssertEqual(harness.link.state, expectedResumedState, label)
        }
    }

    /// `.idle`・`.ready`・恒久終端（`.unknownUARTProfile` / `.invalidIdentifier`）では一時休止せず、非休止中の再開も無操作とします。
    ///
    /// 責務: 休止除外状態の保護と非休止時 `resumeFromExternalUse()` の安全性を確認します。
    func testSuspendForExternalUseIgnoresIdleReadyAndPermanentTerminals() {
        let idleHarness = Harness()
        defer { idleHarness.tearDown() }
        idleHarness.link.suspendForExternalUse()
        idleHarness.link.resumeFromExternalUse()
        XCTAssertFalse(idleHarness.link.isSuspendedForExternalUse)
        XCTAssertEqual(idleHarness.link.state, .idle)

        let readyHarness = Harness()
        defer { readyHarness.tearDown() }
        readyHarness.driveToReady()
        readyHarness.link.suspendForExternalUse()
        XCTAssertFalse(readyHarness.link.isSuspendedForExternalUse)
        XCTAssertEqual(readyHarness.link.state, .ready)

        let invalidHarness = Harness()
        defer { invalidHarness.tearDown() }
        invalidHarness.start(systemIdentifier: "not-a-uuid")
        invalidHarness.link.suspendForExternalUse()
        XCTAssertFalse(invalidHarness.link.isSuspendedForExternalUse)
        XCTAssertEqual(invalidHarness.link.state, .disconnected(.invalidIdentifier))

        let unknownHarness = Harness()
        defer { unknownHarness.tearDown() }
        unknownHarness.startConnectingViaRetrieve()
        unknownHarness.emitConnected()
        unknownHarness.peripheral.emit(.didDiscoverServices(serviceUUIDs: [], errorDescription: nil))
        XCTAssertEqual(unknownHarness.link.state, .disconnected(.unknownUARTProfile))
        unknownHarness.link.suspendForExternalUse()
        XCTAssertFalse(unknownHarness.link.isSuspendedForExternalUse)
        XCTAssertEqual(unknownHarness.link.state, .disconnected(.unknownUARTProfile))
    }

    /// `stop()` および `start(preference:)` が一時休止フラグをクリアし、`stop()` 後の再開を無効化することを検証します。
    ///
    /// 責務: 休止中に停止や再開始が入った場合に古い休止状態が残らないことを確認します。
    func testStopAndStartClearSuspensionFlag() {
        let stopHarness = Harness()
        defer { stopHarness.tearDown() }
        stopHarness.start()
        stopHarness.link.suspendForExternalUse()
        XCTAssertTrue(stopHarness.link.isSuspendedForExternalUse)

        stopHarness.link.stop()
        XCTAssertFalse(stopHarness.link.isSuspendedForExternalUse)
        XCTAssertNil(stopHarness.link.activePreference)
        let callsAfterStop = stopHarness.central.calls
        stopHarness.link.resumeFromExternalUse()
        XCTAssertEqual(stopHarness.central.calls, callsAfterStop)
        XCTAssertEqual(stopHarness.link.state, .idle)

        let restartHarness = Harness()
        defer { restartHarness.tearDown() }
        restartHarness.start()
        restartHarness.link.suspendForExternalUse()
        XCTAssertTrue(restartHarness.link.isSuspendedForExternalUse)
        restartHarness.start()
        XCTAssertFalse(restartHarness.link.isSuspendedForExternalUse)
        XCTAssertEqual(restartHarness.link.state, .awaitingPeripheral)
    }

    /// 休止中に `setForeground(true)` を受けても即座にスキャンを始めず、再開時に前面スキャン（`withServices: nil`）が選ばれることを検証します。
    ///
    /// 責務: 一時休止中の前面フラグ保持と再開時への引き継ぎを確認します。
    func testSetForegroundWhileSuspendedTakesEffectOnResumeWithoutImmediateScan() {
        let harness = Harness()
        defer { harness.tearDown() }
        harness.start()
        harness.link.suspendForExternalUse()
        let callsWhileSuspended = harness.central.calls

        harness.link.setForeground(true)
        XCTAssertEqual(harness.central.calls, callsWhileSuspended)
        XCTAssertEqual(harness.link.state, .idle)
        XCTAssertTrue(harness.link.isSuspendedForExternalUse)

        harness.link.resumeFromExternalUse()
        XCTAssertFalse(harness.link.isSuspendedForExternalUse)
        XCTAssertEqual(harness.link.state, .awaitingPeripheral)
        XCTAssertEqual(harness.central.calls.last, .scanForPeripherals(nil))
    }
}
