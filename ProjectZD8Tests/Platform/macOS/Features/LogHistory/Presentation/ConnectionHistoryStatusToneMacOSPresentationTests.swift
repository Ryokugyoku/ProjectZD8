#if os(macOS)
import SwiftUI
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// 共通の状態トーンからmacOS表示色への対応を検証します。
@MainActor
final class ConnectionHistoryStatusToneMacOSPresentationTests: XCTestCase {
    /// 各トーンは分割前の画面と同じ色になります。
    ///
    /// 責務: neutral / caution / positive / critical / informative の全分岐を確認します。
    func testEachToneMapsToPreviousColor() {
        XCTAssertEqual(ConnectionHistoryStatusTone.neutral.color, .secondary)
        XCTAssertEqual(ConnectionHistoryStatusTone.caution.color, .orange)
        XCTAssertEqual(ConnectionHistoryStatusTone.positive.color, .green)
        XCTAssertEqual(ConnectionHistoryStatusTone.critical.color, .red)
        XCTAssertEqual(ConnectionHistoryStatusTone.informative.color, .blue)
    }

    /// Design System トークン準拠色への対応が全トーンで解決できることを検証します。
    ///
    /// 責務: neutral / caution / positive / critical / informative の `designColor` 分岐を確認します。
    func testEachToneMapsToDesignColorToken() {
        XCTAssertEqual(ConnectionHistoryStatusTone.neutral.designColor, DesignColorTokens.textSecondary)
        XCTAssertEqual(ConnectionHistoryStatusTone.caution.designColor, DesignColorTokens.warningPeakOrange)
        XCTAssertEqual(ConnectionHistoryStatusTone.positive.designColor, DesignColorTokens.connectedGreen)
        XCTAssertEqual(ConnectionHistoryStatusTone.critical.designColor, DesignColorTokens.destructiveRed)
        XCTAssertEqual(ConnectionHistoryStatusTone.informative.designColor, DesignColorTokens.accentCyan)
    }

    /// 汎用契約と Raw状態バッジの色は分割前の画面の三項演算・分岐と一致します。
    ///
    /// 責務: iCloud状態とローカル状態の全ケースで、バッジのトーン経由の色を確認します。
    func testRawStatusBadgeColorsMatchPreviousView() {
        let cloudStates: [ConnectionSessionCloudSyncState] = [.notUploaded, .pending, .uploaded, .failed]
        let localStates: [ConnectionSessionLocalRawState] = [.empty, .available, .removed]
        let cloudColors = cloudStates.map { ConnectionHistoryRawStatusBadge(cloudState: $0).tone.color }
        let expectedCloud: [Color] = cloudStates.map {
            switch $0 {
            case .notUploaded: .secondary
            case .pending: .orange
            case .uploaded: .green
            case .failed: .red
            }
        }
        XCTAssertEqual(cloudColors, expectedCloud)

        let localColors = localStates.map { ConnectionHistoryRawStatusBadge(localState: $0).tone.color }
        let expectedLocal: [Color] = localStates.map { $0 == .available ? .blue : .secondary }
        XCTAssertEqual(localColors, expectedLocal)
    }
}
#endif
