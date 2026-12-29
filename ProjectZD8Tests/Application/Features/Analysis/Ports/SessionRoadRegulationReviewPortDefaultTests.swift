import Foundation
import XCTest
@testable import ProjectZD8
import ZD8Domain

/// `SessionRoadRegulationReviewPort` のデフォルト `reviewWithPrefectures(sessionID:)` 実装と
/// `SessionRoadRegulationReviewResult.WithPrefectures` の既定値を検証します。
@MainActor
final class SessionRoadRegulationReviewPortDefaultTests: XCTestCase {
    /// デフォルト実装のみに依存するテスト用最小ポートです。
    private final class ReviewOnlyPort: SessionRoadRegulationReviewPort {
        var result: Result<SessionRoadRegulationReviewResult, any Error> = .success(.noRegulationData)
        private(set) var receivedSessionIDs: [ConnectionSessionID] = []

        func review(sessionID: ConnectionSessionID) async throws -> SessionRoadRegulationReviewResult {
            receivedSessionIDs.append(sessionID)
            return try result.get()
        }
    }

    /// 責務: デフォルト `reviewWithPrefectures` が `review` の結果を `.empty` 通過県付きで返すことを確かめます。
    func testDefaultReviewWithPrefecturesWrapsReviewResultWithEmptyAvailability() async throws {
        let port = ReviewOnlyPort()
        let sessionID = ConnectionSessionID()
        let review = SessionRoadRegulationReviewModelTestValues.standardReview()
        port.result = .success(.reviewed(review))

        let response = try await port.reviewWithPrefectures(sessionID: sessionID)

        XCTAssertEqual(port.receivedSessionIDs, [sessionID])
        XCTAssertEqual(response, SessionRoadRegulationReviewResult.WithPrefectures(result: .reviewed(review)))
        XCTAssertEqual(response.prefectureAvailability, .empty)
    }

    /// 責務: `review` が投げたエラーや `CancellationError` をデフォルト `reviewWithPrefectures` が握りつぶさず伝播することを確かめます。
    func testDefaultReviewWithPrefecturesPropagatesErrors() async {
        let port = ReviewOnlyPort()
        let sessionID = ConnectionSessionID()
        port.result = .failure(URLError(.timedOut))

        do {
            _ = try await port.reviewWithPrefectures(sessionID: sessionID)
            XCTFail("エラーが伝播されませんでした")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .timedOut)
        } catch {
            XCTFail("想定外のエラーです: \(error)")
        }
    }
}
