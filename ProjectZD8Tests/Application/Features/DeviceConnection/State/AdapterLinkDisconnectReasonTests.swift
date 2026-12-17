import XCTest
@testable import ProjectZD8

/// `AdapterLinkDisconnectReason.isTerminal` の分類を検証します。
final class AdapterLinkDisconnectReasonTests: XCTestCase {
    /// 未知プロファイル・再試行上限超過・不正な識別子は終端です。
    ///
    /// 責務: 自動でやり直さない理由が全て `true` になることを確認します。
    func testTerminalReasons() {
        let reasons: [AdapterLinkDisconnectReason] = [.unknownUARTProfile, .retryLimitExceeded, .invalidIdentifier]
        reasons.forEach { XCTAssertTrue($0.isTerminal, "\($0)") }
    }

    /// Bluetooth利用不可・切断・接続失敗・探索失敗・探索待機超過・書き込み期限切れ(U5 受け入れ条件 2)は終端ではありません。
    ///
    /// 責務: 自動でやり直す理由が説明の有無にかかわらず全て `false` になることを確認します。
    func testNonTerminalReasons() {
        let reasons: [AdapterLinkDisconnectReason] = [
            .bluetoothPoweredOff,
            .bluetoothUnauthorized,
            .bluetoothUnsupported,
            .peripheralDisconnected(errorDescription: nil),
            .peripheralDisconnected(errorDescription: "timeout"),
            .connectionFailed(errorDescription: nil),
            .connectionFailed(errorDescription: "failed"),
            .discoveryFailed(errorDescription: nil),
            .discoveryFailed(errorDescription: "failed"),
            .discoveryTimedOut,
            .writeTimedOut
        ]
        reasons.forEach { XCTAssertFalse($0.isTerminal, "\($0)") }
    }

    /// 再試行上限超過のみ一時終端からのイベント駆動復帰対象であり、恒久エラーや非終端は対象外です。
    ///
    /// 責務: `isRecoverableAfterRetryLimit` と `AdapterLinkState.isRecoverableTerminal` の境界を確認します。
    func testRecoverableAfterRetryLimitOnlyMatchesRetryLimitExceeded() {
        XCTAssertTrue(AdapterLinkDisconnectReason.retryLimitExceeded.isRecoverableAfterRetryLimit)
        XCTAssertTrue(AdapterLinkState.disconnected(.retryLimitExceeded).isRecoverableTerminal)

        let excludedReasons: [AdapterLinkDisconnectReason] = [
            .unknownUARTProfile,
            .invalidIdentifier,
            .bluetoothPoweredOff,
            .peripheralDisconnected(errorDescription: nil),
            .connectionFailed(errorDescription: "failed")
        ]
        for reason in excludedReasons {
            XCTAssertFalse(reason.isRecoverableAfterRetryLimit, "\(reason)")
            XCTAssertFalse(AdapterLinkState.disconnected(reason).isRecoverableTerminal, "\(reason)")
        }
        XCTAssertFalse(AdapterLinkState.idle.isRecoverableTerminal)
        XCTAssertFalse(AdapterLinkState.ready.isRecoverableTerminal)
    }
}
