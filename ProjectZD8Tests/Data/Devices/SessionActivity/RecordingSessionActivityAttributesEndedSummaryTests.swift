import Foundation
import XCTest
@testable import ProjectZD8

/// 共有側 `RecordingSessionActivityAttributes.EndedSummary` の `Codable` 後方互換とラウンドトリップを検証します。
final class RecordingSessionActivityAttributesEndedSummaryTests: XCTestCase {
    /// `pollingLoadNoticeKey` を含まない旧形式 JSON から `decodeIfPresent` で正常復号され `nil` になることを検証します。
    ///
    /// 責務: ActivityKit 共有値型の旧形式ペイロード互換と `nil` 時のキー非出力を確認します。
    func testDecodesLegacyJSONWithoutPollingLoadNoticeKey() throws {
        let expected = RecordingSessionActivityAttributes.EndedSummary(
            drivingSeconds: 420,
            maximumVehicleSpeed: .value(92),
            maximumEngineSpeed: .value(5_800),
            maximumThrottlePosition: .unavailable
        )
        let encoded = try JSONEncoder().encode(expected)
        let dictionary = try XCTUnwrap(try JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNil(dictionary["pollingLoadNoticeKey"])

        var stripped = dictionary
        stripped.removeValue(forKey: "pollingLoadNoticeKey")
        let legacyData = try JSONSerialization.data(withJSONObject: stripped)
        let decoded = try JSONDecoder().decode(RecordingSessionActivityAttributes.EndedSummary.self, from: legacyData)

        XCTAssertEqual(decoded, expected)
        XCTAssertNil(decoded.pollingLoadNoticeKey)
        XCTAssertEqual(decoded.drivingSeconds, 420)
        XCTAssertEqual(decoded.maximumVehicleSpeed, .value(92))
        XCTAssertEqual(decoded.maximumEngineSpeed, .value(5_800))
        XCTAssertEqual(decoded.maximumThrottlePosition, .unavailable)
    }

    /// `pollingLoadNoticeKey` を含む `EndedSummary` が JSON 往復で保たれることを検証します。
    ///
    /// 責務: 注意キー設定時の `encode(to:)` / `init(from:)` ラウンドトリップを確認します。
    func testRoundTripsWithPollingLoadNoticeKey() throws {
        let summary = RecordingSessionActivityAttributes.EndedSummary(
            drivingSeconds: 300,
            maximumVehicleSpeed: .value(110),
            maximumEngineSpeed: .value(6_900),
            maximumThrottlePosition: .value(100),
            pollingLoadNoticeKey: "live_activity.session.ended.polling_load_notice"
        )

        let data = try JSONEncoder().encode(summary)
        let decoded = try JSONDecoder().decode(RecordingSessionActivityAttributes.EndedSummary.self, from: data)

        XCTAssertEqual(decoded, summary)
        XCTAssertEqual(decoded.pollingLoadNoticeKey, "live_activity.session.ended.polling_load_notice")
    }
}
