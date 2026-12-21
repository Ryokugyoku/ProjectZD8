import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `AdapterLinkSupervisionConditions` の稼働条件とリンク準備の判定を検証します。
@MainActor
final class AdapterLinkSupervisionConditionsTests: XCTestCase {
    /// 共通の fixture です。
    private typealias F = AdapterLinkSupervisionFixtures

    /// 開始済み・サインイン済み・既定アダプターが非デモのBLEまたはClassicの時だけ接続対象を返します。
    ///
    /// 責務: 3条件を全て満たした場合にBLE・Classic双方の既定アダプター設定が接続対象になることを確認します。
    func testOperatingPreferenceIsDefaultWhenAllConditionsHold() {
        XCTAssertEqual(F.conditions(defaultAdapterPreference: F.blePreference).operatingPreference, F.blePreference)
        XCTAssertEqual(
            F.conditions(defaultAdapterPreference: F.otherBLEPreference).operatingPreference,
            F.otherBLEPreference
        )
        XCTAssertEqual(
            F.conditions(defaultAdapterPreference: F.classicPreference).operatingPreference,
            F.classicPreference
        )
    }

    /// 監視が開始されていなければ接続対象はありません。
    ///
    /// 責務: `start()` 前・`stop()` 後の条件では接続対象が `nil` になることを確認します。
    func testOperatingPreferenceIsNilWhenSupervisionIsNotStarted() {
        XCTAssertNil(F.conditions(isSupervisionStarted: false).operatingPreference)
    }

    /// 未サインインでは接続対象はありません。
    ///
    /// 責務: サインインしていない条件では既定アダプターがBLEでも接続対象が `nil` になることを確認します。
    func testOperatingPreferenceIsNilWhenSignedOut() {
        XCTAssertNil(F.conditions(isSignedIn: false).operatingPreference)
    }

    /// 既定アダプター未設定・シリアルでは接続対象はありません。
    ///
    /// 責務: 未設定およびUSBシリアルの既定アダプターが接続対象にならないことを確認します。
    func testOperatingPreferenceIsNilWithoutResidentBluetoothDefaultAdapter() {
        XCTAssertNil(F.conditions(defaultAdapterPreference: nil).operatingPreference)
        XCTAssertNil(F.conditions(defaultAdapterPreference: F.serialPreference).operatingPreference)
    }

    /// 接続対象はリンクの開始状態やリンク状態に左右されません。
    ///
    /// 責務: リンク未開始・切断中でも稼働条件だけで接続対象が決まることを確認します。
    func testOperatingPreferenceIgnoresLinkStateAndLinkPreference() {
        let conditions = F.conditions(linkPreference: nil, linkState: .disconnected(.bluetoothPoweredOff))
        XCTAssertEqual(conditions.operatingPreference, F.blePreference)
    }

    /// リンク開始済みかつ直前のリンク状態が `ready` の時だけリンク準備済みです。
    ///
    /// 責務: `isLinkReady` が真になる唯一の組み合わせを確認します。
    func testIsLinkReadyWhenLinkStartedAndReady() {
        XCTAssertTrue(F.conditions(linkPreference: F.blePreference, linkState: .ready).isLinkReady)
    }

    /// リンクを開始していなければ、リンク状態が `ready` でも準備済みではありません。
    ///
    /// 責務: 接続対象のないリンクの `ready` を準備済みとして扱わないことを確認します。
    func testIsLinkReadyIsFalseWithoutLinkPreference() {
        XCTAssertFalse(F.conditions(linkPreference: nil, linkState: .ready).isLinkReady)
    }

    /// `ready` 以外の全てのリンク状態では準備済みではありません。
    ///
    /// 責務: 未開始・広告待ち・接続中・探索中・切断の各状態で `false` になることを確認します。
    func testIsLinkReadyIsFalseForEveryNonReadyLinkState() {
        let states: [AdapterLinkState] = [
            .idle, .awaitingPeripheral, .connecting, .discovering,
            .disconnected(.peripheralDisconnected(errorDescription: nil)), .disconnected(.retryLimitExceeded),
        ]
        for state in states {
            XCTAssertFalse(F.conditions(linkState: state).isLinkReady, "\(state)")
        }
    }

    /// 稼働条件を満たさなくても、開始済みリンクが `ready` なら準備済みです。
    ///
    /// 責務: `isLinkReady` がリンクの事実だけを表し、稼働条件と独立であることを確認します。
    func testIsLinkReadyIsIndependentOfOperatingConditions() {
        XCTAssertTrue(F.conditions(isSignedIn: false, linkState: .ready).isLinkReady)
    }

    /// Demo BLE / Demo Classic アダプター設定は常駐リンクの稼働対象から除外されます。
    ///
    /// 責務: 予約済みデモ識別子を持つBLEおよびClassic設定で `operatingPreference` が `nil` になることを確認します。
    func testOperatingPreferenceExcludesDemoBluetoothAdapters() {
        let demoBLE = DefaultAdapterPreference(
            adapterID: "demo-ble",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothLowEnergy,
            displayName: "Demo BLE",
            systemIdentifier: DemoOBDAdapterIdentifierPolicy.bluetoothSystemIdentifiers[0]
        )
        let demoClassic = DefaultAdapterPreference(
            adapterID: "demo-classic",
            transportMode: .bluetooth,
            connectionTransport: .bluetoothClassic,
            displayName: "Demo Classic",
            systemIdentifier: DemoOBDAdapterIdentifierPolicy.bluetoothSystemIdentifiers[0]
        )
        XCTAssertNil(F.conditions(defaultAdapterPreference: demoBLE).operatingPreference)
        XCTAssertNil(F.conditions(defaultAdapterPreference: demoClassic).operatingPreference)
    }

    /// 手動切断終了理由と接続終端が常駐リンク対象と一致する場合のみ抑止対象と判定します。
    ///
    /// 責務: `shouldHoldAfterExternalUserStop` の一致・不一致・終了理由違いの境界を確認します。
    func testShouldHoldAfterExternalUserStopRequiresSameAdapterAndUserDisconnected() {
        let sameEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.blePreference.systemIdentifier.lowercased(),
            displayName: "Adapter A"
        )
        let otherEndpoint = OBDConnectionEndpoint(
            transport: .bluetoothLowEnergy,
            systemIdentifier: F.otherBLEPreference.systemIdentifier,
            displayName: "Adapter B"
        )

        XCTAssertTrue(
            F.conditions(
                externalAdapterUseEndReason: .userDisconnected,
                externalAdapterUseEndpoint: sameEndpoint
            ).shouldHoldAfterExternalUserStop
        )
        XCTAssertFalse(
            F.conditions(
                externalAdapterUseEndReason: .vehicleNoResponse,
                externalAdapterUseEndpoint: sameEndpoint
            ).shouldHoldAfterExternalUserStop
        )
        XCTAssertFalse(
            F.conditions(
                externalAdapterUseEndReason: .userDisconnected,
                externalAdapterUseEndpoint: otherEndpoint
            ).shouldHoldAfterExternalUserStop
        )
    }

    /// 再試行上限超過の `.terminal` 時のみ回復対象設定を返し、恒久エラーや手動接続中は `nil` です。
    ///
    /// 責務: `recoverableTerminalTargetPreference` の判定条件を確認します。
    func testRecoverableTerminalTargetPreference() {
        XCTAssertEqual(
            F.conditions(linkState: .disconnected(.retryLimitExceeded)).recoverableTerminalTargetPreference,
            F.blePreference
        )
        XCTAssertNil(
            F.conditions(linkState: .disconnected(.retryLimitExceeded), isExternalAdapterUseActive: true)
                .recoverableTerminalTargetPreference
        )
        XCTAssertNil(F.conditions(linkState: .disconnected(.invalidIdentifier)).recoverableTerminalTargetPreference)
        XCTAssertNil(F.conditions(linkState: .disconnected(.unknownUARTProfile)).recoverableTerminalTargetPreference)
        XCTAssertNil(F.conditions(linkState: .ready).recoverableTerminalTargetPreference)
    }

    /// 手動接続開始時の常駐リンク一時休止判定は、開始済みかつ非 `.ready`/`.idle`/恒久終端の時だけ真を返します。
    ///
    /// 責務: `shouldSuspendLinkForExternalUse` の全リンク状態および `linkPreference == nil` の境界を確認します。
    func testShouldSuspendLinkForExternalUse() {
        let suspendable: [AdapterLinkState] = [
            .awaitingPeripheral, .connecting, .discovering,
            .disconnected(.bluetoothPoweredOff), .disconnected(.bluetoothUnauthorized),
            .disconnected(.bluetoothUnsupported), .disconnected(.retryLimitExceeded),
            .disconnected(.peripheralDisconnected(errorDescription: nil)),
            .disconnected(.connectionFailed(errorDescription: nil)),
            .disconnected(.discoveryFailed(errorDescription: nil)),
            .disconnected(.discoveryTimedOut), .disconnected(.writeTimedOut)
        ]
        for state in suspendable {
            XCTAssertTrue(F.conditions(linkState: state).shouldSuspendLinkForExternalUse, "\(state)")
            XCTAssertFalse(F.conditions(linkPreference: nil, linkState: state).shouldSuspendLinkForExternalUse, "\(state)")
        }

        let nonSuspendable: [AdapterLinkState] = [
            .idle, .ready, .disconnected(.unknownUARTProfile), .disconnected(.invalidIdentifier)
        ]
        for state in nonSuspendable {
            XCTAssertFalse(F.conditions(linkState: state).shouldSuspendLinkForExternalUse, "\(state)")
        }
    }

    /// 手動接続終了時の休止再開判定は、休止中・非使用中・リンク設定あり・稼働条件ありの4条件すべてを要求します。
    ///
    /// 責務: `shouldResumeLinkAfterExternalUse` が各条件欠落時に `false` になることを確認します。
    func testShouldResumeLinkAfterExternalUseRequiresAllFourConditions() {
        XCTAssertTrue(F.conditions(linkState: .idle, isLinkSuspendedForExternalUse: true).shouldResumeLinkAfterExternalUse)
        XCTAssertFalse(F.conditions(linkState: .idle, isLinkSuspendedForExternalUse: false).shouldResumeLinkAfterExternalUse)
        XCTAssertFalse(
            F.conditions(linkState: .idle, isExternalAdapterUseActive: true, isLinkSuspendedForExternalUse: true)
                .shouldResumeLinkAfterExternalUse
        )
        XCTAssertFalse(
            F.conditions(linkPreference: nil, linkState: .idle, isLinkSuspendedForExternalUse: true)
                .shouldResumeLinkAfterExternalUse
        )
        XCTAssertFalse(
            F.conditions(isSignedIn: false, linkState: .idle, isLinkSuspendedForExternalUse: true)
                .shouldResumeLinkAfterExternalUse
        )
    }
}
