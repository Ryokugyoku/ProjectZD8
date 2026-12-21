#if os(iOS) || os(macOS)
import XCTest
import ZD8Domain
@testable import ProjectZD8

/// `AppleCoreBluetoothAdapterDiscovery` の入力制約・キャンセル・単調時計タイムアウト注入を検証します。
@MainActor
final class AppleCoreBluetoothAdapterDiscoveryTests: XCTestCase {
    /// USB 指定ではスキャンを行わず `.transportUnsupported` で失敗することを検証します。
    ///
    /// 責務: Bluetooth 以外の物理方式を受け付けない境界ガードを確認します。
    func testDiscoverAdaptersRejectsNonBluetoothMode() async {
        let discovery = AppleCoreBluetoothAdapterDiscovery(sleeper: BLEAdapterLinkMonotonicSleeper())

        do {
            _ = try await discovery.discoverAdapters(for: .usb)
            XCTFail("USB 指定は失敗する必要があります")
        } catch let error as AdapterDiscoveryError {
            XCTAssertEqual(error, .transportUnsupported)
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }

    /// 既にキャンセルされたタスクから呼ぶと即座に `CancellationError` を送出することを検証します。
    ///
    /// 責務: 探索開始前のタスクキャンセル検知を確認します。
    func testDiscoverAdaptersThrowsCancellationErrorWhenAlreadyCancelled() async {
        let discovery = AppleCoreBluetoothAdapterDiscovery(sleeper: BLEAdapterLinkMonotonicSleeper())
        let cancelledTask = Task { @MainActor in
            while !Task.isCancelled { await Task.yield() }
            return try await discovery.discoverAdapters(for: .bluetooth)
        }
        cancelledTask.cancel()

        do {
            _ = try await cancelledTask.value
            XCTFail("キャンセル時は失敗する必要があります")
        } catch is CancellationError {
            // 期待通り
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }

    /// 注入した単調時計スリーパーの期限発火で `stateTimeoutTask` が決着することを検証します。
    ///
    /// 責務: サスペンド耐性スリーパー注入により、CoreBluetooth 状態未到達時にハングせず終了することを確認します。
    func testStateTimeoutCompletesDiscoveryUsingInjectedMonotonicSleeper() async {
        let clock = ManualMonotonicClock()
        let sleeper = BLEAdapterLinkMonotonicSleeper(clock: clock) { _ in
            clock.advance(byNanoseconds: 3_000_000_000)
            await Task.yield()
        }
        let discovery = AppleCoreBluetoothAdapterDiscovery(sleeper: sleeper)

        do {
            _ = try await discovery.discoverAdapters(for: .bluetooth)
            // 環境の Bluetooth が poweredOn の場合は空スキャンも起きうるため結果種別は環境依存とし、ハングしないことを保証
        } catch let error as AdapterDiscoveryError {
            XCTAssertTrue(
                [
                    AdapterDiscoveryError.bluetoothStateUnavailable,
                    .bluetoothUnsupported,
                    .bluetoothPoweredOff,
                    .bluetoothUnauthorized
                ].contains(error),
                "想定外エラー: \(error)"
            )
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }
}
#endif
