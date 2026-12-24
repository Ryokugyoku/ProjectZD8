import Foundation
import XCTest
@testable import ProjectZD8

/// Application 側 `RecordingSessionActivityEndedSummary` の `Codable` 後方互換とラウンドトリップを検証します。
final class RecordingSessionActivityEndedSummaryTests: XCTestCase {
    /// `pollingLoadNoticeKey` を含まない旧形式 JSON から `decodeIfPresent` で正常復号され `nil` になることを検証します。
    ///
    /// 責務: Live Activity / 永続ペイロードの旧データ互換デコードと、`encode` 時の `nil` キー省略を確認します。
    func testDecodesLegacyJSONWithoutPollingLoadNoticeKey() throws {
        let legacySummary = RecordingSessionActivityEndedSummary(
            startedAt: Date(timeIntervalSince1970: 1_000),
            endedAt: Date(timeIntervalSince1970: 1_600),
            maximums: RecordingSessionActivityMaximums(
                vehicleSpeed: .value(85),
                engineSpeed: .value(6_000),
                throttlePosition: .unavailable
            )
        )
        let encoded = try JSONEncoder().encode(legacySummary)
        let dictionary = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(dictionary["pollingLoadNoticeKey"])

        // 念のため明示的に pollingLoadNoticeKey キーを持たない辞書を再エンコードしてデコード確認
        var stripped = dictionary
        stripped.removeValue(forKey: "pollingLoadNoticeKey")
        let legacyData = try JSONSerialization.data(withJSONObject: stripped)
        let decoded = try JSONDecoder().decode(RecordingSessionActivityEndedSummary.self, from: legacyData)

        XCTAssertEqual(decoded, legacySummary)
        XCTAssertNil(decoded.pollingLoadNoticeKey)
        XCTAssertEqual(decoded.drivingDuration, 600)
        XCTAssertEqual(decoded.maximums.vehicleSpeed, .value(85))
    }

    /// `pollingLoadNoticeKey` を保持した状態で JSON エンコード・デコードの往復が一致することを検証します。
    ///
    /// 責務: 注意キー設定時のシリアライズ・デシリアライズで値が欠落しないことを確認します。
    func testRoundTripsWithPollingLoadNoticeKey() throws {
        let summary = RecordingSessionActivityEndedSummary(
            startedAt: Date(timeIntervalSince1970: 2_000),
            endedAt: Date(timeIntervalSince1970: 2_450),
            maximums: RecordingSessionActivityMaximums(
                vehicleSpeed: .value(100),
                engineSpeed: .value(7_200),
                throttlePosition: .value(98.5)
            ),
            pollingLoadNoticeKey: RecordingSessionActivityContent.pollingLoadNoticeKey
        )

        let data = try JSONEncoder().encode(summary)
        let decoded = try JSONDecoder().decode(RecordingSessionActivityEndedSummary.self, from: data)

        XCTAssertEqual(decoded, summary)
        XCTAssertEqual(decoded.pollingLoadNoticeKey, "live_activity.session.ended.polling_load_notice")
    }
}
